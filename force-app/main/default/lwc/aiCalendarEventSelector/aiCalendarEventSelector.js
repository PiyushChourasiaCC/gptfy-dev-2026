import { LightningElement, track, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getCalendarEventsByRange from '@salesforce/apex/AICalendarSyncController.getCalendarEventsByRange';
import importCalendarEvents from '@salesforce/apex/AICalendarSyncController.importCalendarEvents';
import checkCalendarAccess from '@salesforce/apex/AICalendarSyncController.checkCalendarAccess';
import getTotalImportedEventCount from '@salesforce/apex/AICalendarSyncController.getTotalImportedEventCount';
import gptfyLogo from '@salesforce/resourceUrl/gptfyl';

export default class aiCalendarEventSelector extends LightningElement {
    @api recordId;

    @track events = [];
    @track isLoading = true;
    @track isImporting = false;
    @track isCalendarAccessible = false;
    @track calendarEmail = '';
    @track selectedRange = 'thisWeek';
    @track selectedProvider = 'MICROSOFT_GRAPH'; // Default to Outlook
    @track totalImportedCount = 0; // Total imported events across ALL records (from database)
    
    // Search state
    searchKey = '';
    debounceTimeout;

    // Avatar gradient colors
    gradients = [
        'linear-gradient(135deg, #f093fb 0%, #f5576c 100%)',
        'linear-gradient(135deg, #667eea 0%, #764ba2 100%)',
        'linear-gradient(135deg, #fa709a 0%, #fee140 100%)',
        'linear-gradient(135deg, #30cfd0 0%, #330867 100%)',
        'linear-gradient(135deg, #4facfe 0%, #00f2fe 100%)',
        'linear-gradient(135deg, #a8edea 0%, #fed6e3 100%)',
        'linear-gradient(135deg, #ff9a9e 0%, #fecfef 100%)',
        'linear-gradient(135deg, #ffecd2 0%, #fcb69f 100%)'
    ];

    connectedCallback() {
        this.checkAccess();
    }

    async checkAccess() {
        this.isLoading = true;
        try {
            const result = await checkCalendarAccess({ provider: this.selectedProvider });
            this.isCalendarAccessible = result.isAccessible;
            this.calendarEmail = result.ownerEmail || '';

            // Auto-detect provider from the response if not yet set
            if (result.provider && !this.selectedProvider) {
                this.selectedProvider = result.provider;
            }

            // Default to MICROSOFT_GRAPH if still null (so provider switch shows)
            if (!this.selectedProvider) {
                this.selectedProvider = 'MICROSOFT_GRAPH';
            }

            if (this.isCalendarAccessible) {
                await this.loadEvents();
            }
        } catch (error) {
            this.isCalendarAccessible = false;
            // Default provider so switch shows even on error
            if (!this.selectedProvider) {
                this.selectedProvider = 'MICROSOFT_GRAPH';
            }
        } finally {
            this.isLoading = false;
        }
    }

    handleProviderSwitch(event) {
        const provider = event.currentTarget.dataset.provider;
        if (provider && provider !== this.selectedProvider) {
            this.selectedProvider = provider;
            this.events = [];
            this.checkAccess();
        }
    }

    async loadEvents() {
        this.isLoading = true;
        try {
            const response = await getCalendarEventsByRange({
                rangeType: this.selectedRange,
                provider: this.selectedProvider,
                searchTerm: this.searchKey
            });

            if (response.error) {
                this.showToastMessage(response.error, 'error');
                this.events = [];
                return;
            }

            this.events = (response.events || []).map(evt => this.formatEvent(evt, response.importedEvents));
            
            // Load total imported count from database
            this.loadTotalImportedCount();
        } catch (error) {
            this.showToastMessage('Failed to load calendar events: ' + this.getErrorMessage(error), 'error');
            this.events = [];
        } finally {
            this.isLoading = false;
        }
    }
    
    /**
     * Load total imported event count from database
     * This queries the total count of Event records imported from calendar providers
     */
    async loadTotalImportedCount() {
        try {
            const count = await getTotalImportedEventCount();
            this.totalImportedCount = count || 0;
        } catch (error) {
            // Silent fail - use page count as fallback
            console.error('Error loading total imported count:', error);
        }
    }

    formatEvent(evt, importedMap) {
        const isImported = evt.isImported || (importedMap && importedMap[evt.iCalUID]);

        // Build linked badge label and class if there's a linked record
        let linkedBadgeLabel = null;
        let linkedBadgeClass = 'badge linked';
        if (evt.linkedRecordName) {
            linkedBadgeLabel = evt.linkedRecordName; // Match email style - just the name, no type
            // Apply record-type-specific styling
            const recordType = (evt.linkedRecordType || '').toLowerCase();
            if (recordType === 'contact') {
                linkedBadgeClass = 'badge linked-contact';
            } else if (recordType === 'lead') {
                linkedBadgeClass = 'badge linked-lead';
            } else if (recordType === 'account') {
                linkedBadgeClass = 'badge linked-account';
            } else if (recordType === 'opportunity') {
                linkedBadgeClass = 'badge linked-opportunity';
            }
        }

        // Generate initials and avatar
        const initials = this.getInitials(evt.subject);
        const avatarStyle = `background: ${this.getAvatarGradient(evt.subject)}`;

        // Build row class
        let rowClass = 'event-row';
        if (isImported) rowClass += ' imported';
        if (evt.isAllDay) rowClass += ' allday';

        return {
            ...evt,
            selected: false,
            isImported: isImported,
            formattedTime: this.formatEventTime(evt),
            hasAttendees: evt.attendees && evt.attendees.length > 0,
            attendeeCount: evt.attendees ? evt.attendees.length : 0,
            attendeeEmails: this.formatAttendeeEmails(evt.attendees),
            linkedBadgeLabel: linkedBadgeLabel,
            linkedBadgeClass: linkedBadgeClass,
            initials: initials,
            avatarStyle: avatarStyle,
            rowClass: rowClass
        };
    }

    getInitials(subject) {
        if (!subject) return '📅';
        // NO REGEX - simple split by space and filter empty
        const words = subject.trim().split(' ').filter(w => w.length > 0);
        if (words.length >= 2) {
            return (words[0].charAt(0) + words[1].charAt(0)).toUpperCase();
        }
        return subject.substring(0, 2).toUpperCase();
    }

    getAvatarGradient(subject) {
        let hash = 0;
        for (let i = 0; i < (subject || '').length; i++) {
            hash = subject.charCodeAt(i) + ((hash << 5) - hash);
        }
        return this.gradients[Math.abs(hash) % this.gradients.length];
    }

    formatEventTime(evt) {
        if (!evt.startDateTime) return '';

        const start = new Date(evt.startDateTime);
        const end = evt.endDateTime ? new Date(evt.endDateTime) : null;

        const options = {
            weekday: 'short',
            month: 'short',
            day: 'numeric',
            hour: evt.isAllDay ? undefined : 'numeric',
            minute: evt.isAllDay ? undefined : '2-digit'
        };

        let timeStr = start.toLocaleDateString('en-US', options);

        if (end && !evt.isAllDay) {
            timeStr += ' - ' + end.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
        }

        return timeStr;
    }

    formatAttendeeEmails(attendees) {
        if (!attendees || attendees.length === 0) return '';

        const emails = attendees
            .filter(att => !att.isOrganizer)
            .slice(0, 3)
            .map(att => att.email);

        let result = emails.join(', ');
        if (attendees.length > 3) {
            result += ` +${attendees.length - 3} more`;
        }

        return result;
    }

    handleRangeChange(event) {
        this.selectedRange = event.currentTarget.dataset.range;
        this.loadEvents();
    }

    handleSearch(event) {
        this.searchKey = event.target.value;
        
        clearTimeout(this.debounceTimeout);
        this.debounceTimeout = setTimeout(() => {
            this.loadEvents();
        }, 500);
    }

    handleRefresh() {
        if (this.isCalendarAccessible) {
            this.loadEvents();
        } else {
            this.checkAccess();
        }
    }

    /**
     * Handle checkbox click directly
     * Stops propagation to prevent double-toggle from row click
     */
    handleCheckboxClick(event) {
        event.stopPropagation();

        const eventId = event.target.dataset.eventId;
        const isChecked = event.target.checked;

        // Don't allow selection of imported events
        if (event.target.disabled) {
            event.target.checked = false;
            return;
        }

        this.updateEventSelection(eventId, isChecked);
    }

    handleRowClick(event) {
        // Don't toggle if clicking checkbox (handled by handleCheckboxClick)
        if (event.target.type === 'checkbox') {
            return;
        }

        // Don't toggle if clicking on meeting link
        if (event.target.tagName === 'A') {
            return;
        }

        const eventId = event.currentTarget.dataset.eventId;
        const checkbox = event.currentTarget.querySelector('input[type="checkbox"]');

        // Don't toggle if already imported
        if (checkbox && checkbox.disabled) {
            return;
        }

        // Toggle checkbox state
        const newCheckedState = !checkbox.checked;
        checkbox.checked = newCheckedState;

        this.updateEventSelection(eventId, newCheckedState);
    }

    /**
     * Common method to update event selection state
     */
    updateEventSelection(eventId, isSelected) {
        this.events = this.events.map(evt => {
            if (evt.eventId === eventId) {
                return { ...evt, selected: isSelected };
            }
            return evt;
        });
    }

    handleMeetingLinkClick(event) {
        // Prevent row click from triggering
        event.stopPropagation();
    }

    handleEventSelect(event) {
        const eventId = event.target.dataset.eventId;
        this.updateEventSelection(eventId, event.target.checked);
    }

    handleClearSelection() {
        this.events = this.events.map(evt => ({ ...evt, selected: false }));
    }

    handleLogoError(event) {
        // Hide logo if it fails to load
        event.target.style.display = 'none';
    }

    async handleImportSelected() {
        const selectedEvents = this.events.filter(evt => evt.selected && !evt.isImported);

        if (selectedEvents.length === 0) {
            this.showToastMessage('No events selected for import', 'warning');
            return;
        }

        this.isImporting = true;
        try {
            const eventIds = selectedEvents.map(evt => evt.eventId);
            const result = await importCalendarEvents({
                eventIds,
                provider: this.selectedProvider
            });

            if (result.successCount > 0) {
                // Build detailed message including match info
                let message = `Imported ${result.successCount} event(s)`;

                if (result.matchedCount > 0) {
                    message += ` • ${result.matchedCount} linked to records`;

                    // Show details of matched records
                    if (result.matchedEvents && result.matchedEvents.length > 0) {
                        const matchDetails = result.matchedEvents
                            .slice(0, 3)
                            .map(m => {
                                const name = m.whoName || m.whatName;
                                const type = m.whoType || m.whatType;
                                return `${name} (${type})`;
                            })
                            .join(', ');
                        message += `: ${matchDetails}`;
                        if (result.matchedEvents.length > 3) {
                            message += ` +${result.matchedEvents.length - 3} more`;
                        }
                    }
                }

                if (result.duplicateCount > 0) {
                    message += ` • ${result.duplicateCount} already existed`;
                }

                this.showToastMessage(message, 'success');

                // Refresh the list to update imported status
                await this.loadEvents();
            } else if (result.duplicateCount > 0) {
                this.showToastMessage(`${result.duplicateCount} event(s) were already imported`, 'info');
            } else if (result.errors && result.errors.length > 0) {
                this.showToastMessage('Import failed: ' + result.errors[0], 'error');
            }
        } catch (error) {
            this.showToastMessage('Failed to import events: ' + this.getErrorMessage(error), 'error');
        } finally {
            this.isImporting = false;
        }
    }

    showToastMessage(message, variant) {
        const titles = {
            success: 'Success',
            error: 'Error',
            warning: 'Warning',
            info: 'Info'
        };
        this.dispatchEvent(new ShowToastEvent({
            title: titles[variant] || 'Info',
            message: message,
            variant: variant
        }));
    }

    getErrorMessage(error) {
        if (typeof error === 'string') return error;
        if (error.body && error.body.message) return error.body.message;
        if (error.message) return error.message;
        return 'Unknown error';
    }

    // Getters for computed properties
    get logoUrl() {
        return gptfyLogo;
    }

    get authenticationSettingsUrl() {
        return '/lightning/settings/personal/ExternalCredentials/home';
    }

    get totalEvents() {
        return this.events ? this.events.length : 0;
    }

    get importedCount() {
        // Return total imported count from database (across ALL records, not just current page)
        return this.totalImportedCount;
    }

    get hasEvents() {
        return this.events && this.events.length > 0;
    }

    get hasSelection() {
        return this.events && this.events.some(evt => evt.selected && !evt.isImported);
    }

    get selectedCount() {
        return this.events ? this.events.filter(evt => evt.selected && !evt.isImported).length : 0;
    }

    // Selection bar class - floating pill animation
    get selectionBarClass() {
        return this.hasSelection ? 'selection-bar active' : 'selection-bar';
    }

    // Loading overlay class
    get loadingOverlayClass() {
        return this.isImporting ? 'loading-overlay active' : 'loading-overlay';
    }

    // Filter button classes
    get past7DaysFilterClass() {
        return this.selectedRange === 'past7Days' ? 'active' : '';
    }

    get thisWeekFilterClass() {
        return this.selectedRange === 'thisWeek' ? 'active' : '';
    }

    get nextWeekFilterClass() {
        return this.selectedRange === 'nextWeek' ? 'active' : '';
    }

    get thisMonthFilterClass() {
        return this.selectedRange === 'thisMonth' ? 'active' : '';
    }

    // Keep old getters for backwards compatibility
    get past7DaysVariant() {
        return this.selectedRange === 'past7Days' ? 'brand' : 'neutral';
    }

    get thisWeekVariant() {
        return this.selectedRange === 'thisWeek' ? 'brand' : 'neutral';
    }

    get nextWeekVariant() {
        return this.selectedRange === 'nextWeek' ? 'brand' : 'neutral';
    }

    get thisMonthVariant() {
        return this.selectedRange === 'thisMonth' ? 'brand' : 'neutral';
    }

    // Provider switch getters
    get gmailSwitchClass() {
        return 'provider-btn' + (this.selectedProvider === 'GOOGLE_CALENDAR' ? ' active' : '');
    }

    get outlookSwitchClass() {
        return 'provider-btn' + (this.selectedProvider === 'MICROSOFT_GRAPH' ? ' active' : '');
    }

    get showProviderSwitch() {
        // Always show provider switch so users can switch between providers
        return true;
    }

    get calendarTitle() {
        return this.calendarEmail || (this.selectedProvider === 'GOOGLE_CALENDAR' ? 'Google Calendar' : 'Outlook Calendar');
    }

    get notAccessibleMessage() {
        if (this.selectedProvider === 'GOOGLE_CALENDAR') {
            return 'Google Calendar access is not available. Please ensure the calendar.readonly scope is granted in your Google OAuth configuration.';
        }
        return 'Outlook Calendar access is not available. Please ensure the Calendars.Read permission is granted in your Microsoft 365 / Azure AD configuration.';
    }
}
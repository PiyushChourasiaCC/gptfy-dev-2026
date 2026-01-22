import { LightningElement, api, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';

// Apex methods
import getExchangeEmails from '@salesforce/apex/AIExchangeEmailController.getExchangeEmails';
import importSelectedEmails from '@salesforce/apex/AIExchangeEmailController.importSelectedEmails';
import autoMatch from '@salesforce/apex/AIExchangeEmailController.autoMatch';
import getAuthenticationDetails from '@salesforce/apex/AIExchangeEmailController.getAuthenticationDetails';
import getSmartMatches from '@salesforce/apex/AIExchangeEmailController.getSmartMatches';
import getTotalImportedEmailCount from '@salesforce/apex/AIExchangeEmailController.getTotalImportedEmailCount';
import searchRecords from '@salesforce/apex/AIUniversalSearchController.searchRecords';
import getRecentRecords from '@salesforce/apex/AIRecentRecordsController.getRecentRecords';

import gptfyLogo from '@salesforce/resourceUrl/gptfyl';



export default class aiExchangeEmailSelector extends NavigationMixin(LightningElement) {
    // Public properties
    @api recordId; // Parent record context
    @api objectApiName; // Parent object type
    @api flexipageRegionWidth; // Detect if in narrow region for compact mode

    // Tracked properties
    @track emails = [];
    @track selectedEmails = [];
    @track isLoading = true;
    @track error;
    @track isAuthenticated = false;
    @track smartMatches = [];
    @track recentRecords = [];
    @track searchResults = [];
    @track isSearchingRecords = false;
    @track selectedProvider = 'MICROSOFT_GRAPH'; // Default to Outlook
    @track userEmailAddress = ''; // Authenticated user's email
    @track totalImportedCount = 0; // Total imported emails across ALL records (from database)

    // Pagination
    currentPage = 1;
    pageSize = 50;
    totalEmails = 0;
    totalEmailsFetched = false; // Flag to track if we've fetched initial total count
    hasMoreEmails = false; // Tracks if there are more emails to fetch
    nextPageToken = null; // For Gmail cursor-based pagination
    pageTokens = [null]; // Store tokens for each page (index = page - 1)
    pageEmailCounts = [0]; // Track actual email count per page (index = page - 1)
    cumulativeEmailCount = 0; // Running total of emails fetched across all pages

    // Filters
    searchKey = '';
    activeFilter = 'today';

    // UI state
    showLoadingOverlay = false;
    loadingMessage = '✨ Loading your inbox...';
    loadingSubtext = 'Connecting to email provider';
    lastSyncTime = 'Just now';

    // Debounce timeout
    debounceTimeout;
    searchDebounceTimeout;


    /**
     * Handle record search in association panel
     */
    handleRecordSearch(event) {
        const searchKey = event.target.value;

        clearTimeout(this.searchDebounceTimeout);

        if (!searchKey || searchKey.length < 2) {
            this.searchResults = [];
            this.isSearchingRecords = false;
            return;
        }

        this.isSearchingRecords = true;

        this.searchDebounceTimeout = setTimeout(() => {
            this.performRecordSearch(searchKey);
        }, 300);
    }

    /**
     * Perform SOSL search
     */
    async performRecordSearch(searchTerm) {
        try {
            const results = await searchRecords({ searchTerm: searchTerm });
            this.searchResults = results;
        } catch (error) {
            this.searchResults = [];
        } finally {
            this.isSearchingRecords = false;
        }
    }

    /**
     * Handle adding an association
     */
    async handleAddAssociation(event) {
        // Get the record ID from the element's data-id attribute
        // We'll use the key (recordId) to look up the full record
        const clickedElement = event.currentTarget;
        const recordIdFromKey = clickedElement.getAttribute('data-id');

        // Find the record in our arrays
        let record = null;

        // Check search results first
        if (this.searchResults && this.searchResults.length > 0) {
            record = this.searchResults.find(r => r.recordId === recordIdFromKey);
        }

        // Then check smart matches
        if (!record && this.smartMatches && this.smartMatches.length > 0) {
            record = this.smartMatches.find(m => m.recordId === recordIdFromKey);
        }

        // Finally check recent records
        if (!record && this.recentRecords && this.recentRecords.length > 0) {
            record = this.recentRecords.find(r => r.recordId === recordIdFromKey);
        }

        // Validation
        if (!record || !record.recordId) {
            this.showToast('Error', 'Unable to identify the record. Please try again.', 'error');
            return;
        }

        if (this.selectedEmails.length === 0) {
            this.showToast('Warning', 'Please select at least one email to associate', 'warning');
            return;
        }

        const recordName = record.name || record.recordName || 'record';

        this.showLoadingOverlay = true;
        this.loadingMessage = `Linking to ${recordName}...`;
        this.loadingSubtext = 'Creating email records in Salesforce';

        try {
            const messageIds = this.selectedEmails.map(email => email.id);

            const result = await importSelectedEmails({
                messageIds: messageIds,
                parentRecordId: record.recordId,
                providerType: this.selectedProvider
            });

            // Wait for smooth UX
            await this.delay(1000);

            if (result.success) {
                let message = `Successfully linked ${result.successCount} email(s) to ${recordName}`;

                if (result.duplicateCount > 0) {
                    message += ` (${result.duplicateCount} skipped)`;
                }

                this.showToast('Success', message, 'success');

                // Remove processed emails from list
                this.selectedEmails.forEach(email => {
                    this.removeEmailFromList(email.id);
                });

                // Clear selection and association panel
                this.clearSelection();
                this.smartMatches = [];
                this.searchResults = [];
                this.searchKey = ''; // Clear search if any

                // Refresh total imported count
                this.loadTotalImportedCount();

                // Dispatch event
                this.dispatchEvent(new CustomEvent('emailsimported', {
                    detail: { count: result.successCount, parentId: record.recordId }
                }));
            } else {
                throw new Error(result.error || 'Association failed');
            }
        } catch (error) {
            this.handleError(error);
        } finally {
            this.showLoadingOverlay = false;
        }
    }
    get providerOptions() {
        return [
            { label: 'Microsoft Outlook', value: 'MICROSOFT_GRAPH' },
            { label: 'Gmail', value: 'GMAIL' }
        ];
    }

    handleProviderChange(event) {
        this.selectedProvider = event.detail.value;
        this.resetPagination();
        this.emails = [];
        this.checkAuthentication();
    }

    handleProviderSwitch(event) {
        const provider = event.currentTarget.dataset.provider;
        if (provider && provider !== this.selectedProvider) {
            this.selectedProvider = provider;
            this.resetPagination();
            this.emails = [];
            this.checkAuthentication();
        }
    }

    /**
     * Reset all pagination state to initial values
     */
    resetPagination() {
        this.currentPage = 1;
        this.pageTokens = [null];
        this.pageEmailCounts = [0];
        this.totalEmails = 0;
        this.totalEmailsFetched = false; // Reset flag so total will be fetched again
        this.hasMoreEmails = false;
        this.nextPageToken = null;
        this.cumulativeEmailCount = 0;
    }

    /**
     * Lifecycle hook - component connected to DOM
     */
    connectedCallback() {
        this.checkAuthentication();
        this.loadRecentRecords(); // Mock data for now
    }

    /**
     * Handle retry connection button click
     */
    handleRetryConnection() {
        // Set loading state immediately before async call
        this.isLoading = true;
        this.isAuthenticated = false;
        // Small delay to ensure UI updates before API call
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            this.checkAuthentication();
        }, 100);
    }

    /**
     * Check authentication and get user email address
     * On first load (selectedProvider is null), auto-detects which provider user is authenticated with
     */
    async checkAuthentication() {
        this.isLoading = true;
        try {
            // Pass selected provider to check auth for that specific provider
            // If null, backend auto-detects which provider user is logged into
            const result = await getAuthenticationDetails({ providerType: this.selectedProvider });

            if (result.success) {
                this.isAuthenticated = result.isAuthenticated;
                this.userEmailAddress = result.userEmail;

                // Always update provider from result (handles auto-detection on first load)
                if (result.providerType) {
                    this.selectedProvider = result.providerType;
                }

                if (this.isAuthenticated) {
                    this.loadEmails();
                    this.loadTotalImportedCount(); // Load total imported count from database
                } else {
                    // Not authenticated - show appropriate message based on detected/selected provider
                    const providerName = this.selectedProvider === 'GMAIL' ? 'Gmail' : 'Outlook';
                    this.error = `Please authenticate with ${providerName}`;
                }
            } else {
                this.error = result.error || 'Failed to check authentication';
            }
        } catch (error) {
            this.handleError(error);
        } finally {
            // Only set isLoading to false if we're not authenticated
            // (if authenticated, loadEmails() will manage the loading state)
            if (!this.isAuthenticated) {
                this.isLoading = false;
            }
        }
    }

    /**
     * Load emails from the selected email provider
     */
    async loadEmails() {
        this.isLoading = true;
        this.error = undefined;

        try {
            const offset = (this.currentPage - 1) * this.pageSize;
            // Get the page token for the current page (Gmail uses cursor-based pagination)
            const pageToken = this.pageTokens[this.currentPage - 1] || null;

            const result = await getExchangeEmails({
                recordLimit: this.pageSize,
                offset: offset,
                filterCriteria: this.buildFilterCriteria(),
                searchTerm: this.searchKey,
                providerType: this.selectedProvider,
                pageToken: pageToken
            });

            if (result.success) {
                this.emails = this.processEmailData(result.emails);
                this.lastSyncTime = 'Just now';

                // Track actual email count for this page
                const currentPageEmailCount = this.emails.length;
                this.pageEmailCounts[this.currentPage - 1] = currentPageEmailCount;

                // Store the nextPageToken for the next page (Gmail pagination)
                if (result.nextPageToken) {
                    this.nextPageToken = result.nextPageToken;
                    this.pageTokens[this.currentPage] = result.nextPageToken;
                } else {
                    this.nextPageToken = null;
                }

                // Calculate cumulative email count (sum of all pages visited)
                this.cumulativeEmailCount = 0;
                for (let i = 0; i < this.currentPage; i++) {
                    this.cumulativeEmailCount += this.pageEmailCounts[i] || 0;
                }

                // Handle total count - update on every page load since filters may change
                // Only use the API totalCount if it's available (> 0)
                if (result.totalCount && result.totalCount > 0) {
                    this.totalEmails = result.totalCount;
                    this.totalEmailsFetched = true;
                } else if (!this.totalEmailsFetched) {
                    // Fallback: estimate based on current page if API didn't return count
                    this.totalEmails = this.emails.length;
                }

                // Determine if there are more emails
                if (this.selectedProvider === 'GMAIL') {
                    // Gmail uses cursor-based pagination with nextPageToken
                    this.hasMoreEmails = !!result.nextPageToken;

                    // Update total when we reach the last page (now we know exact count)
                    if (!this.hasMoreEmails && this.cumulativeEmailCount > 0) {
                        this.totalEmails = this.cumulativeEmailCount;
                    }
                } else {
                    // Microsoft Graph uses offset-based pagination
                    // Primary: use hasMore flag from API (checks @odata.nextLink)
                    if (result.hasMore !== undefined && result.hasMore !== null) {
                        this.hasMoreEmails = result.hasMore;
                    } else if (this.totalEmails > 0) {
                        // Secondary: compare cumulative count vs total
                        this.hasMoreEmails = this.cumulativeEmailCount < this.totalEmails;
                    } else {
                        // Fallback: if we got a full page, assume there might be more
                        this.hasMoreEmails = this.emails.length >= this.pageSize;
                    }
                }

                console.log('Pagination Debug:', {
                    provider: this.selectedProvider,
                    currentPage: this.currentPage,
                    pageSize: this.pageSize,
                    emailsOnPage: this.emails.length,
                    cumulativeCount: this.cumulativeEmailCount,
                    totalEmails: this.totalEmails,
                    hasMoreEmails: this.hasMoreEmails,
                    isLastPage: this.emails.length < this.pageSize || !this.hasMoreEmails,
                    resultHasMore: result.hasMore,
                    resultTotalCount: result.totalCount,
                    nextPageToken: result.nextPageToken || null
                });

                // Load smart matches for the first email if available
                if (this.emails.length > 0) {
                    this.loadSmartMatches(this.emails[0]);
                }
            } else {
                throw new Error(result.error || 'Failed to load emails');
            }
        } catch (error) {
            this.handleError(error);
        } finally {
            this.isLoading = false;
        }
    }

    /**
     * Load total imported email count from database
     * This queries the total count of EmailMessage or Task records imported from email providers
     */
    async loadTotalImportedCount() {
        try {
            const count = await getTotalImportedEmailCount();
            this.totalImportedCount = count || 0;
        } catch (error) {
            // Silent fail - use page count as fallback
            console.error('Error loading total imported count:', error);
        }
    }

    /**
     * Process raw email data from Graph API
     * Sorts emails by receivedDateTime descending (newest first)
     */
    processEmailData(emails) {
        if (!emails || emails.length === 0) return [];

        // Sort emails by received time (newest first)
        const sortedEmails = [...emails].sort((a, b) => {
            const dateA = a.receivedDateTime ? new Date(a.receivedDateTime).getTime() : 0;
            const dateB = b.receivedDateTime ? new Date(b.receivedDateTime).getTime() : 0;
            return dateB - dateA;
        });

        return sortedEmails.map(email => {
            // Determine avatar gradient based on sender name
            const senderName = email.from?.emailAddress?.name || email.from?.emailAddress?.address;
            const avatarGradient = this.getAvatarGradient(senderName);

            // Map associations to badges with deduplication
            let associationBadges = [];
            if (email.associations && email.associations.length > 0) {
                const seen = new Set();
                associationBadges = email.associations
                    .filter(assoc => {
                        const key = `${assoc.type}:${assoc.name}`;
                        if (seen.has(key)) {
                            return false;
                        }
                        seen.add(key);
                        return true;
                    })
                    .map((assoc, index) => {
                        let cssClass = 'badge badge-link';
                        if (assoc.type === 'Account') cssClass += ' badge-account';
                        else if (assoc.type === 'Opportunity') cssClass += ' badge-opportunity';
                        else if (assoc.type === 'Case') cssClass += ' badge-case';
                        else if (assoc.type === 'Contact') cssClass += ' badge-contact';
                        else cssClass += ' badge-default';

                        return {
                            key: `${email.id}-${assoc.type}-${assoc.name}-${index}`,
                            name: assoc.name,
                            type: assoc.type,
                            recordId: assoc.recordId,
                            cssClass: cssClass
                        };
                    });
            }

            // Check if email is already imported
            const isImported = email.isImported || false;

            // Build row class - add 'imported' class if already imported
            let rowClass = email.isRead ? 'email-row read' : 'email-row unread';
            if (isImported) {
                rowClass += ' imported';
            }

            return {
                id: email.id,
                subject: email.subject || '(No Subject)',
                bodyPreview: email.bodyPreview || '',
                fromName: email.from?.emailAddress?.name || email.from?.emailAddress?.address || 'Unknown',
                fromAddress: email.from?.emailAddress?.address || '',
                fromInitials: this.getInitials(email.from?.emailAddress?.name),
                receivedTime: new Date(email.receivedDateTime),
                receivedTimeFormatted: this.formatTime(email.receivedDateTime),
                hasAttachments: email.hasAttachments,
                isImportant: email.importance === 'high',
                isRead: email.isRead,
                isImported: isImported,
                selected: this.selectedEmails.some(e => e.id === email.id) && !isImported,
                rowClass: rowClass,
                avatarStyle: `background: ${avatarGradient}`,
                hasAssociations: associationBadges.length > 0,
                associationBadges: associationBadges
            };
        });
    }

    /**
     * Get initials from full name
     */
    getInitials(name) {
        if (!name) return '??';

        const parts = name.split(' ');
        if (parts.length >= 2) {
            return (parts[0].charAt(0) + parts[parts.length - 1].charAt(0)).toUpperCase();
        }
        return name.substring(0, 2).toUpperCase();
    }

    /**
     * Get deterministic avatar gradient based on name
     */
    getAvatarGradient(name) {
        const gradients = [
            'linear-gradient(135deg, #f093fb 0%, #f5576c 100%)',
            'linear-gradient(135deg, #667eea 0%, #764ba2 100%)',
            'linear-gradient(135deg, #fa709a 0%, #fee140 100%)',
            'linear-gradient(135deg, #30cfd0 0%, #330867 100%)',
            'linear-gradient(135deg, #4facfe 0%, #00f2fe 100%)',
            'linear-gradient(135deg, #a8edea 0%, #fed6e3 100%)',
            'linear-gradient(135deg, #ff9a9e 0%, #fecfef 100%)',
            'linear-gradient(135deg, #ffecd2 0%, #fcb69f 100%)'
        ];

        // Simple hash function for deterministic color selection
        let hash = 0;
        for (let i = 0; i < (name || '').length; i++) {
            hash = name.charCodeAt(i) + ((hash << 5) - hash);
        }

        return gradients[Math.abs(hash) % gradients.length];
    }

    /**
     * Format datetime for display
     */
    formatTime(dateTimeStr) {
        if (!dateTimeStr) return '';

        const emailDate = new Date(dateTimeStr);
        const now = new Date();
        const diffMs = now - emailDate;
        const diffHours = Math.floor(diffMs / (1000 * 60 * 60));
        const diffDays = Math.floor(diffMs / (1000 * 60 * 60 * 24));

        if (diffHours < 1) {
            return 'Just now';
        } else if (diffHours < 2) {
            return '1 hour ago';
        } else if (diffHours < 24) {
            return `${diffHours} hours ago`;
        } else if (diffDays === 1) {
            return 'Yesterday';
        } else if (diffDays < 7) {
            return `${diffDays} days ago`;
        } else {
            return emailDate.toLocaleDateString('en-US', {
                month: 'short',
                day: 'numeric',
                year: 'numeric'
            });
        }
    }

    /**
     * Build OData filter criteria based on active filters
     */
    buildFilterCriteria() {
        let filters = [];

        // Search filter REMOVED - handled by searchTerm parameter
        // When searching, don't apply other filters to avoid conflicts
        if (this.searchKey) {
            return '';
        }

        // Date filter
        if (this.activeFilter === 'today') {
            const today = new Date();
            today.setHours(0, 0, 0, 0);
            filters.push(`receivedDateTime ge ${today.toISOString()}`);
        }

        // Unread filter
        if (this.activeFilter === 'unread') {
            filters.push('isRead eq false');
        }

        // Has attachments filter
        if (this.activeFilter === 'files') {
            filters.push('hasAttachments eq true');
        }

        return filters.length > 0 ? filters.join(' and ') : '';
    }

    /**
     * Handle checkbox click directly
     * Stops propagation to prevent double-toggle from row click
     */
    handleCheckboxClick(event) {
        event.stopPropagation();

        const emailId = event.target.dataset.emailId;
        const isChecked = event.target.checked;

        // Find the email
        const email = this.emails.find(e => e.id === emailId);

        // Don't allow selection of imported emails
        if (email && email.isImported) {
            event.target.checked = false;
            return;
        }

        this.updateEmailSelection(emailId, isChecked, email);
    }

    /**
     * Handle row selection toggle
     */
    handleRowSelection(event) {
        // Don't toggle if clicking checkbox (handled by handleCheckboxClick)
        if (event.target.type === 'checkbox') {
            return;
        }

        // Don't toggle if clicking quick import button
        if (event.target.classList.contains('quick-btn')) {
            return;
        }

        const emailId = event.currentTarget.dataset.emailId;
        const checkbox = event.currentTarget.querySelector('input[type="checkbox"]');

        // Find the email to check if it's imported
        const email = this.emails.find(e => e.id === emailId);

        // Don't allow selection of imported emails
        if (email && email.isImported) {
            return;
        }

        // Toggle checkbox state
        const newCheckedState = !checkbox.checked;
        checkbox.checked = newCheckedState;

        this.updateEmailSelection(emailId, newCheckedState, email);
    }

    /**
     * Common method to update email selection state
     */
    updateEmailSelection(emailId, isSelected, email) {
        // Update selected emails array
        if (isSelected) {
            if (email && !this.selectedEmails.find(e => e.id === emailId)) {
                this.selectedEmails.push(email);
            }
            // Load smart matches for the newly selected email
            this.loadSmartMatches(email);
        } else {
            this.selectedEmails = this.selectedEmails.filter(e => e.id !== emailId);

            // If another email is selected, show its matches, otherwise clear
            if (this.selectedEmails.length > 0) {
                this.loadSmartMatches(this.selectedEmails[this.selectedEmails.length - 1]);
            } else {
                this.smartMatches = [];
            }
        }

        // Update email selected state in main list
        this.emails = this.emails.map(e => {
            if (e.id === emailId) {
                return { ...e, selected: isSelected };
            }
            return e;
        });
    }

    /**
     * Handle quick import of single email
     */
    async handleQuickImport(event) {
        event.stopPropagation();

        const emailId = event.currentTarget.dataset.emailId;
        const email = this.emails.find(e => e.id === emailId);

        if (!email) return;

        // Show loading overlay
        this.showLoadingOverlay = true;
        this.loadingMessage = '✨ Importing your email...';
        this.loadingSubtext = 'GPTfy is preparing your email for AI magic';

        try {
            const result = await importSelectedEmails({
                messageIds: [emailId],
                parentRecordId: this.recordId,
                providerType: this.selectedProvider
            });

            // Wait minimum 1.5s for smooth UX
            await this.delay(1500);

            this.showLoadingOverlay = false;

            if (result.success && result.successCount > 0) {
                // Show success toast
                this.showToast(
                    'Success',
                    '🎉 Email imported successfully!',
                    'success'
                );

                // Remove email from list with animation
                this.removeEmailFromList(emailId);

                // Refresh total imported count
                this.loadTotalImportedCount();

                // Dispatch event for parent components
                this.dispatchEvent(new CustomEvent('emailimported', {
                    detail: { emailId: emailId, count: 1 }
                }));
            } else {
                throw new Error(result.error || 'Import failed');
            }
        } catch (error) {
            this.showLoadingOverlay = false;
            this.handleError(error);
        }
    }

    /**
     * Handle batch import of selected emails
     */
    async handleBatchImport() {
        if (this.selectedEmails.length === 0) {
            this.showToast('Warning', 'Please select at least one email', 'warning');
            return;
        }

        // Show loading overlay
        this.showLoadingOverlay = true;
        this.loadingMessage = '✨ Importing your emails...';
        this.loadingSubtext = `Processing ${this.selectedEmails.length} emails`;

        try {
            const messageIds = this.selectedEmails.map(email => email.id);

            const result = await importSelectedEmails({
                messageIds: messageIds,
                parentRecordId: this.recordId,
                providerType: this.selectedProvider
            });

            // Wait minimum 2s for smooth UX
            await this.delay(2000);

            this.showLoadingOverlay = false;

            if (result.success) {
                let message = `Successfully imported ${result.successCount} email(s)!`;

                if (result.duplicateCount > 0) {
                    message += ` (${result.duplicateCount} duplicates skipped)`;
                }

                this.showToast('Success', `🎉 ${message}`, 'success');

                // Remove imported emails from list
                this.selectedEmails.forEach(email => {
                    this.removeEmailFromList(email.id);
                });

                // Clear selection
                this.clearSelection();

                // Refresh total imported count
                this.loadTotalImportedCount();

                // Dispatch event
                this.dispatchEvent(new CustomEvent('emailsimported', {
                    detail: { count: result.successCount }
                }));
            } else {
                throw new Error(result.error || 'Import failed');
            }
        } catch (error) {
            this.showLoadingOverlay = false;
            this.handleError(error);
        }
    }

    /**
     * Handle auto-match of selected emails (2-phase approach)
     * Phase 1: Quick logical matching (< 1 second)
     * Phase 2: AI enhancement (async, optional)
     */
    async handleAutoSyncWithAI() {
        if (this.selectedEmails.length === 0) {
            this.showToast('Warning', 'Please select at least one email', 'warning');
            return;
        }

        // Check 20-email limit
        const MAX_EMAILS = 20;
        if (this.selectedEmails.length > MAX_EMAILS) {
            this.showToast(
                'Too Many Emails Selected',
                `Please select ${MAX_EMAILS} or fewer emails per sync. You have ${this.selectedEmails.length} selected. You can run multiple syncs if needed.`,
                'warning'
            );
            return;
        }

        // Updated confirmation message for quick matching
        const confirmed = confirm(
            `Auto-match ${this.selectedEmails.length} email(s)?\n\n` +
            'Quick Match will:\n' +
            '• Instantly match emails by sender address\n' +
            '• Find related Contacts, Leads, and Accounts\n' +
            '• Associate with Opportunities and Cases\n' +
            '• Create records with smart associations'
        );

        if (!confirmed) return;

        // Show loading overlay
        this.showLoadingOverlay = true;
        this.loadingMessage = '⚡ Quick Match in Progress...';
        this.loadingSubtext = `Matching ${this.selectedEmails.length} emails`;

        try {
            const messageIds = this.selectedEmails.map(email => email.id);

            // Call the new autoMatch method instead of autoSyncWithAI
            const result = await autoMatch({
                messageIds: messageIds,
                contextRecordId: this.recordId,
                providerType: this.selectedProvider
            });

            // Wait minimum 2s for smooth UX
            await this.delay(2000);

            this.showLoadingOverlay = false;

            if (result.success) {
                // Build detailed success message based on match results
                const unmatchedCount = result.unmatchedCount || 0;
                const matchedCount = result.successCount || 0;
                const duplicateCount = result.duplicateCount || 0;
                const excludedCount = result.excludedCount || 0;

                let toastVariant = 'success';
                let title = 'Auto-Match Complete';
                let message = '';

                // Handle excluded emails first
                if (excludedCount > 0 && matchedCount === 0 && unmatchedCount === 0) {
                    // All emails were excluded by filters
                    toastVariant = 'warning';
                    title = 'Emails Excluded';
                    message = `${excludedCount} email(s) excluded by filter settings (marketing/confidential/internal).`;
                    if (duplicateCount > 0) {
                        message += ` ${duplicateCount} duplicate(s) skipped.`;
                    }
                } else if (matchedCount > 0 && unmatchedCount === 0) {
                    // All emails matched successfully
                    message = `${matchedCount} email(s) matched and imported!`;
                    if (excludedCount > 0) {
                        message += ` ${excludedCount} excluded by filters.`;
                    }
                    if (duplicateCount > 0) {
                        message += ` (${duplicateCount} duplicates skipped)`;
                    }
                } else if (matchedCount === 0 && unmatchedCount > 0) {
                    // No emails matched
                    toastVariant = 'warning';
                    title = 'No Matches Found';
                    message = `${unmatchedCount} email(s) could not be matched. Check bell notifications for details.`;
                    if (excludedCount > 0) {
                        message += ` ${excludedCount} excluded by filters.`;
                    }
                } else if (matchedCount > 0 && unmatchedCount > 0) {
                    // Some matched, some didn't
                    toastVariant = 'warning';
                    message = `${matchedCount} matched and imported. ${unmatchedCount} not matched (see bell notifications).`;
                    if (excludedCount > 0) {
                        message += ` ${excludedCount} excluded by filters.`;
                    }
                    if (duplicateCount > 0) {
                        message += ` ${duplicateCount} duplicates skipped.`;
                    }
                } else {
                    // Edge case - nothing happened
                    toastVariant = 'info';
                    message = 'No emails were processed.';
                    if (duplicateCount > 0) {
                        message = `${duplicateCount} duplicate(s) skipped - emails already imported.`;
                    }
                }

                this.showToast(title, message, toastVariant);

                // Show detailed match results if available
                if (result.matchResults && result.matchResults.length > 0) {
                    this.showMatchResultsSummary(result.matchResults);
                }

                // Remove synced emails from list
                this.selectedEmails.forEach(email => {
                    this.removeEmailFromList(email.id);
                });

                // Clear selection
                this.clearSelection();

                // Refresh total imported count
                this.loadTotalImportedCount();

                // Dispatch event
                this.dispatchEvent(new CustomEvent('emailsimported', {
                    detail: {
                        count: result.successCount,
                        aiPowered: true,
                        matchResults: result.matchResults
                    }
                }));
            } else {
                throw new Error(result.error || 'AI sync failed');
            }
        } catch (error) {
            this.showLoadingOverlay = false;
            this.handleError(error);
        }
    }

    /**
     * Show match results summary (placeholder for future UI enhancement)
     */
    showMatchResultsSummary(matchResults) {
        // Match results are available for future UI modal enhancement
        // Currently handled via toast notifications
    }

    /**
     * Remove email from list with animation
     */
    removeEmailFromList(emailId) {
        // Remove from emails array
        this.emails = this.emails.filter(e => e.id !== emailId);

        // Update counts
        this.totalEmails = Math.max(0, this.totalEmails - 1);
        this.cumulativeEmailCount = Math.max(0, this.cumulativeEmailCount - 1);

        // Update the current page's email count
        if (this.pageEmailCounts[this.currentPage - 1] > 0) {
            this.pageEmailCounts[this.currentPage - 1]--;
        }
    }

    /**
     * Clear all selections
     */
    clearSelection() {
        this.selectedEmails = [];

        // Uncheck all checkboxes in data
        this.emails = this.emails.map(e => ({ ...e, selected: false }));
    }

    /**
     * Handle search input
     */
    handleSearch(event) {
        this.searchKey = event.target.value;

        // Debounce search
        clearTimeout(this.debounceTimeout);
        this.debounceTimeout = setTimeout(() => {
            this.resetPagination();
            this.loadEmails();
        }, 500);
    }

    /**
     * Handle filter chip click
     */
    handleFilterClick(event) {
        this.activeFilter = event.currentTarget.dataset.filter;
        this.resetPagination();
        this.loadEmails();
    }

    /**
     * Handle refresh button click
     */
    handleRefresh() {
        this.showLoadingOverlay = true;
        this.loadingMessage = '🔄 Refreshing your inbox...';
        this.loadingSubtext = 'Checking for new emails';
        this.resetPagination();

        this.loadEmails().finally(() => {
            setTimeout(() => {
                this.showLoadingOverlay = false;
            }, 1000);
        });
    }

    /**
     * Handle previous page
     */
    handlePreviousPage() {
        if (this.currentPage > 1) {
            this.currentPage--;
            this.loadEmails();
        }
    }

    /**
     * Handle next page
     */
    handleNextPage() {
        if (!this.isLastPage) {
            this.currentPage++;
            this.loadEmails();
        }
    }



    /**
     * Load Smart Matches from Apex
     */
    async loadSmartMatches(email) {
        if (!email) return;

        try {
            const matches = await getSmartMatches({
                senderEmail: email.fromAddress,
                senderName: email.fromName,
                subject: email.subject
            });

            this.smartMatches = matches;
        } catch (error) {
            this.smartMatches = [];
        }
    }

    /**
     * Load recent records from Salesforce
     */
    async loadRecentRecords() {
        try {
            this.recentRecords = await getRecentRecords();
        } catch (error) {
            this.recentRecords = [];
        }
    }

    /**
     * Handle error
     */
    handleError(error) {
        this.error = error.body?.message || error.message || 'An unexpected error occurred';
        this.isLoading = false;
        this.showLoadingOverlay = false;

        // Check for 401 Unauthorized
        if (this.error.includes('401') || this.error.includes('Unauthorized')) {
            this.isAuthenticated = false;
            this.error = 'Session expired. Please re-authenticate with Microsoft Exchange.';
        }

        this.showToast('Error', this.error, 'error');
    }

    /**
     * Show toast notification
     */
    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({
            title: title,
            message: message,
            variant: variant
        }));
    }

    /**
     * Delay helper for smooth UX
     */
    delay(ms) {
        return new Promise(resolve => setTimeout(resolve, ms));
    }

    /**
     * Handle click on association badge to navigate to the linked record
     * Opens the record in a console tab/subtab instead of a new browser tab
     */
    handleAssociationClick(event) {
        event.stopPropagation(); // Prevent row selection
        
        const recordId = event.currentTarget.dataset.recordId;
        const recordType = event.currentTarget.dataset.recordType;
        
        if (!recordId) {
            return;
        }

        // Navigate to the record page in console tab
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: recordId,
                objectApiName: recordType,
                actionName: 'view'
            }
        });
    }

    // Computed properties

    get hasEmails() {
        return this.emails && this.emails.length > 0;
    }

    get hasSelection() {
        return this.selectedEmails.length > 0;
    }

    get selectionCount() {
        return this.selectedEmails.length;
    }

    get selectionBarClass() {
        return this.hasSelection ? 'selection-bar active' : 'selection-bar';
    }

    get loadingOverlayClass() {
        return this.showLoadingOverlay ? 'loading-overlay active' : 'loading-overlay';
    }

    get unreadCount() {
        // This is an approximation based on loaded emails, ideally should come from API
        return this.emails.filter(e => !e.isRead).length;
    }

    get importedCount() {
        // Return total imported count from database (across ALL records, not just current page)
        return this.totalImportedCount;
    }

    /**
     * Get the starting email number for the current page (1-indexed)
     */
    get pageStart() {
        if (this.emails.length === 0) return 0;
        // Simple offset-based calculation: (page - 1) * pageSize + 1
        return (this.currentPage - 1) * this.pageSize + 1;
    }

    /**
     * Get the ending email number for the current page
     */
    get pageEnd() {
        if (this.emails.length === 0) return 0;
        // Start position + number of emails on current page - 1
        return this.pageStart + this.emails.length - 1;
    }

    /**
     * Check if we're on the first page
     */
    get isFirstPage() {
        return this.currentPage === 1;
    }

    /**
     * Check if we're on the last page
     */
    get isLastPage() {
        // No emails loaded means we're at the last page
        if (this.emails.length === 0) return true;

        // If we have fewer emails than page size, it's definitely the last page
        if (this.emails.length < this.pageSize) return true;

        // Primary check: use hasMoreEmails flag (set from API response)
        if (!this.hasMoreEmails) return true;

        // Secondary check: if we have totalEmails and cumulative >= total, it's the last page
        if (this.totalEmails > 0 && this.cumulativeEmailCount >= this.totalEmails) return true;

        return false;
    }

    /**
     * Get display text for total emails (with "+" for Gmail estimates)
     */
    get totalEmailsDisplay() {
        if (this.selectedProvider === 'GMAIL' && this.hasMoreEmails) {
            // For Gmail, show estimate with "+" to indicate there may be more
            return this.totalEmails + '+';
        }
        return this.totalEmails;
    }

    // Filter classes
    get todayFilterClass() { return this.activeFilter === 'today' ? 'active' : ''; }
    get unreadFilterClass() { return this.activeFilter === 'unread' ? 'active' : ''; }
    get filesFilterClass() { return this.activeFilter === 'files' ? 'active' : ''; }

    // Provider switch classes
    get gmailSwitchClass() { return 'provider-btn' + (this.selectedProvider === 'GMAIL' ? ' active' : ''); }
    get outlookSwitchClass() { return 'provider-btn' + (this.selectedProvider === 'MICROSOFT_GRAPH' ? ' active' : ''); }

    // Show provider switch only when a provider is detected/selected
    get showProviderSwitch() { return this.selectedProvider != null; }

    // Logo
    get logoUrl() {
        return gptfyLogo;
    }

    get hasSmartMatches() {
        return this.smartMatches && this.smartMatches.length > 0;
    }

    get smartMatchCount() {
        return this.smartMatches.length;
    }

    get hasSearchResults() {
        return this.searchResults && this.searchResults.length > 0;
    }

    get showSmartMatches() {
        return !this.hasSearchResults && this.hasSmartMatches;
    }

    get showRecentRecords() {
        return !this.hasSearchResults && !this.hasSmartMatches; // Or show always if space permits
    }

    get providerDisplayName() {
        return this.selectedProvider === 'GMAIL'
            ? 'Gmail'
            : 'Microsoft Exchange / Outlook';
    }

    get notAccessibleMessage() {
        const providerName = this.selectedProvider === 'GMAIL' ? 'Gmail' : 'Outlook';
        return `${providerName} access is not available. Please ensure the mail.read scope is granted in your ${providerName === 'Gmail' ? 'Google' : 'Microsoft'} OAuth configuration.`;
    }

    get inboxTitle() {
        return this.userEmailAddress || (this.selectedProvider === 'GMAIL' ? 'Gmail' : 'Exchange');
    }

    get isCompactMode() {
        return this.flexipageRegionWidth === 'SMALL';
    }

    get hasCurrentRecord() {
        // Returns true if we have a parent record context (not in standalone view)
        return this.recordId != null && this.recordId !== '';
    }

    get authenticationSettingsUrl() {
        // URL to External Credentials settings page
        return '/lightning/settings/personal/ExternalCredentials/home';
    }
}
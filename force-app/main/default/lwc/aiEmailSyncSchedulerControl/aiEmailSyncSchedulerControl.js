import { LightningElement, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';
import WS_SYNC_LOG_OBJECT from '@salesforce/schema/AI_Workspace_Sync_Log__c';

import getSchedulerStatus from '@salesforce/apex/AIEmailSyncSchedulerController.getSchedulerStatus';
import getRecentSyncLogs from '@salesforce/apex/AIEmailSyncSchedulerController.getRecentSyncLogs';
import startScheduler from '@salesforce/apex/AIEmailSyncSchedulerController.startScheduler';
import stopScheduler from '@salesforce/apex/AIEmailSyncSchedulerController.stopScheduler';
import runSyncNow from '@salesforce/apex/AIEmailSyncSchedulerController.runSyncNow';

export default class aiEmailSyncSchedulerControl extends NavigationMixin(LightningElement) {
    @track isLoading = true;
    @track error;
    @track activeTab = 'logs';

    // Scheduler status
    @track isRunning = false;
    @track syncEnabled = false;
    @track calendarSyncEnabled = false;
    @track taskSyncEnabled = false;
    @track frequencyMinutes = 60;
    @track nextRunTime;
    @track lastRunTime;
    @track jobState;

    // All settings
    @track settings = {};

    // Sync logs
    @track syncLogs = [];
    @track logsLoading = false;

    // Sync log table columns (using wrapper field names for namespace compatibility)
    logColumns = [
        {
            label: 'Date',
            fieldName: 'createdDate',
            type: 'date',
            typeAttributes: {
                month: 'short',
                day: '2-digit',
                hour: '2-digit',
                minute: '2-digit'
            },
            sortable: true
        },
        {
            label: 'User',
            fieldName: 'userName',
            type: 'text'
        },
        {
            label: 'Status',
            fieldName: 'status',
            type: 'text',
            cellAttributes: {
                class: { fieldName: 'statusClass' }
            }
        },
        {
            label: 'Fetched',
            fieldName: 'emailsFetched',
            type: 'number'
        },
        {
            label: 'Matched',
            fieldName: 'emailsMatched',
            type: 'number'
        },
        {
            label: 'Imported',
            fieldName: 'emailsImported',
            type: 'number'
        },
        {
            label: 'Excluded',
            fieldName: 'emailsExcluded',
            type: 'number'
        },
        {
            label: 'Time (s)',
            fieldName: 'processingTimeSeconds',
            type: 'number'
        },
        {
            label: '',
            type: 'button-icon',
            fixedWidth: 60,
            typeAttributes: {
                iconName: 'utility:preview',
                title: 'View Details',
                variant: 'bare',
                alternativeText: 'View'
            }
        }
    ];

    connectedCallback() {
        this.loadStatus();
        this.loadSyncLogs();
    }

    async loadStatus() {
        this.isLoading = true;
        this.error = null;

        try {
            const result = await getSchedulerStatus();

            if (result.success) {
                this.isRunning = result.isRunning;
                this.syncEnabled = result.syncEnabled;
                this.calendarSyncEnabled = result.calendarSyncEnabled;
                this.taskSyncEnabled = result.taskSyncEnabled;
                this.frequencyMinutes = result.frequencyMinutes;
                this.nextRunTime = result.nextRunTime;
                this.lastRunTime = result.lastRunTime;
                this.jobState = result.state;
                this.settings = result.settings || {};
            } else {
                this.error = result.error;
            }
        } catch (err) {
            this.error = err.body?.message || err.message || 'Failed to load status';
        } finally {
            this.isLoading = false;
        }
    }

    async loadSyncLogs() {
        this.logsLoading = true;
        try {
            const logs = await getRecentSyncLogs({ limitCount: 20 });
            // Wrapper already provides userName, just add statusClass
            this.syncLogs = logs.map(log => ({
                ...log,
                userName: log.userName || 'Unknown',
                statusClass: log.status === 'Completed' ? 'slds-text-color_success' :
                            log.status === 'Failed' ? 'slds-text-color_error' : ''
            }));
        } catch (err) {
            // Error logged silently - UI will show empty state
        } finally {
            this.logsLoading = false;
        }
    }

    handleTabChange(event) {
        this.activeTab = event.target.value;
        if (this.activeTab === 'logs') {
            this.loadSyncLogs();
        }
    }

    handleRowAction(event) {
        const row = event.detail.row;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: row.Id,
                objectApiName: WS_SYNC_LOG_OBJECT.objectApiName,
                actionName: 'view'
            }
        });
    }

    async handleStart() {
        this.isLoading = true;

        try {
            const result = await startScheduler();

            if (result.success) {
                this.updateFromResult(result);
                this.showToast('Success', 'Email sync scheduler started', 'success');
            } else if (result.type === 'warning') {
                // Show warning toast for configuration issues
                this.showToast('Warning', result.message, 'warning');
            } else {
                throw new Error(result.error);
            }
        } catch (err) {
            this.showToast('Error', err.body?.message || err.message, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    async handleStop() {
        this.isLoading = true;

        try {
            const result = await stopScheduler();

            if (result.success) {
                this.updateFromResult(result);
                this.showToast('Success', 'Email sync scheduler stopped', 'success');
            } else {
                throw new Error(result.error);
            }
        } catch (err) {
            this.showToast('Error', err.body?.message || err.message, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    async handleRunNow() {
        this.isLoading = true;

        try {
            const result = await runSyncNow();

            if (result.success) {
                this.showToast('Success', result.message || 'Sync started', 'success');
                // Refresh logs after a moment
                setTimeout(() => {
                    this.loadStatus();
                    this.loadSyncLogs();
                }, 3000);
            } else if (result.type === 'warning') {
                // Show warning toast for configuration issues
                this.showToast('Warning', result.message, 'warning');
                this.isLoading = false;
            } else {
                throw new Error(result.error);
            }
        } catch (err) {
            this.showToast('Error', err.body?.message || err.message, 'error');
            this.isLoading = false;
        }
    }

    handleRefresh() {
        this.loadStatus();
        this.loadSyncLogs();
    }

    handleRefreshLogs() {
        this.loadSyncLogs();
    }

    handleViewAllLogs() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: {
                objectApiName: WS_SYNC_LOG_OBJECT.objectApiName,
                actionName: 'list'
            },
            state: {
                filterName: 'Recent'
            }
        });
    }

    updateFromResult(result) {
        this.isRunning = result.isRunning;
        this.syncEnabled = result.syncEnabled;
        this.calendarSyncEnabled = result.calendarSyncEnabled;
        this.taskSyncEnabled = result.taskSyncEnabled;
        this.frequencyMinutes = result.frequencyMinutes;
        this.nextRunTime = result.nextRunTime;
        this.lastRunTime = result.lastRunTime;
        this.jobState = result.state;
        this.settings = result.settings || {};
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({
            title,
            message,
            variant
        }));
    }

    // Computed properties
    get statusLabel() {
        return this.isRunning ? 'Running' : 'Stopped';
    }

    get statusVariant() {
        return this.isRunning ? 'success' : 'warning';
    }

    get formattedNextRun() {
        if (!this.nextRunTime) return 'Not scheduled';
        return this.formatDateTime(this.nextRunTime);
    }

    get formattedLastRun() {
        if (!this.lastRunTime) return 'Never';
        return this.formatDateTime(this.lastRunTime);
    }

    get frequencyLabel() {
        if (!this.frequencyMinutes) return 'Not configured';
        if (this.frequencyMinutes < 60) {
            return `Every ${this.frequencyMinutes} minutes`;
        } else if (this.frequencyMinutes === 60) {
            return 'Every hour';
        } else {
            const hours = Math.floor(this.frequencyMinutes / 60);
            return `Every ${hours} hour${hours > 1 ? 's' : ''}`;
        }
    }

    get showStartButton() {
        return !this.isRunning;
    }

    get showStopButton() {
        return this.isRunning;
    }

    get showContent() {
        return !this.isLoading;
    }

    get syncEnabledLabel() {
        return this.syncEnabled ? 'Enabled' : 'Disabled';
    }

    get syncEnabledVariant() {
        return this.syncEnabled ? 'success' : 'light';
    }

    get statusBadgeClass() {
        return this.isRunning ? 'slds-badge_success' : 'slds-badge_warning';
    }

    get syncEnabledBadgeClass() {
        return this.syncEnabled ? 'slds-badge_success' : 'slds-badge_lightest';
    }

    // Settings computed properties
    get lookbackHours() {
        return this.settings.lookbackHours || 24;
    }

    get maxUsersPerBatch() {
        return this.settings.maxUsersPerBatch || 10;
    }

    get maxEmailsPerUser() {
        return this.settings.maxEmailsPerUser || 50;
    }

    get notifyUsers() {
        return this.settings.notifyUsers !== false;
    }

    get excludeMarketing() {
        return this.settings.excludeMarketing !== false;
    }

    get excludeConfidential() {
        return this.settings.excludeConfidential !== false;
    }

    get excludeInternal() {
        return this.settings.excludeInternal !== false;
    }

    get internalDomains() {
        return this.settings.internalDomains || 'Not configured';
    }

    get queueableDelayMinutes() {
        return this.settings.queueableDelayMinutes || 1;
    }

    get emailsPerBatch() {
        return this.settings.emailsPerBatch || 20;
    }

    // Calendar settings computed properties
    get calendarSyncEnabledLabel() {
        return this.calendarSyncEnabled ? 'Enabled' : 'Disabled';
    }

    get calendarSyncBadgeClass() {
        return this.calendarSyncEnabled ? 'slds-badge_success' : 'slds-badge_lightest';
    }

    get calendarLookbackDays() {
        return this.settings.calendarLookbackDays || 7;
    }

    get calendarLookaheadDays() {
        return this.settings.calendarLookaheadDays || 30;
    }

    get maxCalendarEventsPerUser() {
        return this.settings.maxCalendarEventsPerUser || 50;
    }

    get notCalendarSyncEnabled() {
        return !this.calendarSyncEnabled;
    }

    // Task sync settings computed properties
    get taskSyncEnabledLabel() {
        return this.taskSyncEnabled ? 'Enabled' : 'Disabled';
    }

    get notTaskSyncEnabled() {
        return !this.taskSyncEnabled;
    }

    get maxTasksPerUser() {
        return this.settings.maxTasksPerUser || 50;
    }

    get includeCompletedTasks() {
        return this.settings.includeCompletedTasks === true;
    }

    get notIncludeCompletedTasks() {
        return !this.includeCompletedTasks;
    }

    get includeCompletedTasksLabel() {
        return this.includeCompletedTasks ? 'Yes' : 'No';
    }

    get hasLogs() {
        return this.syncLogs && this.syncLogs.length > 0;
    }

    get logCount() {
        return this.syncLogs ? this.syncLogs.length : 0;
    }

    // Negated getters for template (LWC doesn't allow unary expressions)
    get notSyncEnabled() {
        return !this.syncEnabled;
    }

    get notNotifyUsers() {
        return !this.notifyUsers;
    }

    get notExcludeMarketing() {
        return !this.excludeMarketing;
    }

    get notExcludeConfidential() {
        return !this.excludeConfidential;
    }

    get notExcludeInternal() {
        return !this.excludeInternal;
    }

    get noLogs() {
        return !this.hasLogs;
    }

    get notLogsLoading() {
        return !this.logsLoading;
    }

    get noNextRunTime() {
        return !this.nextRunTime;
    }

    get noLastRunTime() {
        return !this.lastRunTime;
    }

    get statusIcon() {
        return this.isRunning ? 'utility:check' : 'utility:close';
    }

    get notifyUsersLabel() {
        return this.notifyUsers ? 'Yes' : 'No';
    }

    get excludeMarketingLabel() {
        return this.excludeMarketing ? 'Yes' : 'No';
    }

    get excludeConfidentialLabel() {
        return this.excludeConfidential ? 'Yes' : 'No';
    }

    get excludeInternalLabel() {
        return this.excludeInternal ? 'Yes' : 'No';
    }

    // Public domains settings computed properties
    get excludePublicDomains() {
        return this.settings.excludePublicDomains !== false;
    }

    get notExcludePublicDomains() {
        return !this.excludePublicDomains;
    }

    get excludePublicDomainsLabel() {
        return this.excludePublicDomains ? 'Yes' : 'No';
    }

    formatDateTime(dateTimeStr) {
        if (!dateTimeStr) return '';
        const dt = new Date(dateTimeStr);
        return dt.toLocaleString('en-US', {
            month: 'short',
            day: 'numeric',
            hour: 'numeric',
            minute: '2-digit',
            hour12: true
        });
    }
}
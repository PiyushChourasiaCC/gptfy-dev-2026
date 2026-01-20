import { LightningElement, track, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';
import getTasks from '@salesforce/apex/AITaskSyncController.getTasks';
import getTaskLists from '@salesforce/apex/AITaskSyncController.getTaskLists';
import importTasks from '@salesforce/apex/AITaskSyncController.importTasks';
import checkTaskAccess from '@salesforce/apex/AITaskSyncController.checkTaskAccess';
import getTotalImportedTaskCount from '@salesforce/apex/AITaskSyncController.getTotalImportedTaskCount';
import gptfyLogo from '@salesforce/resourceUrl/gptfyl';

export default class aiTaskSelector extends NavigationMixin(LightningElement) {
    @api recordId;

    @track tasks = [];
    @track taskLists = [];
    @track isLoading = true;
    @track isImporting = false;
    @track isTaskAccessible = false;
    @track userEmail = '';
    @track selectedList = 'all';
    @track selectedFilter = 'pending'; // pending, all, completed
    @track searchKey = '';
    @track selectedProvider = 'MICROSOFT_GRAPH'; // 'GOOGLE_TASKS' or 'MICROSOFT_GRAPH'
    @track totalImportedCount = 0; // Total imported tasks across ALL records (from database)

    // Avatar gradient colors (same as calendar/email)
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
            const result = await checkTaskAccess({ providerType: this.selectedProvider });
            this.isTaskAccessible = result.isAccessible;
            this.userEmail = result.userEmail || '';

            if (this.isTaskAccessible) {
                await this.loadTaskLists();
                await this.loadTasks();
            }
        } catch (error) {
            this.isTaskAccessible = false;
        } finally {
            this.isLoading = false;
        }
    }

    async loadTaskLists() {
        try {
            this.taskLists = await getTaskLists();
        } catch (error) {
            // Silently handle - task lists may not be available
        }
    }

    async loadTasks() {
        this.isLoading = true;
        try {
            const includeCompleted = this.selectedFilter === 'all' || this.selectedFilter === 'completed';
            const response = await getTasks({
                listFilter: this.selectedList,
                includeCompleted: includeCompleted,
                maxResults: 50
            });

            if (response.error) {
                this.showToastMessage(response.error, 'error');
                this.tasks = [];
                return;
            }

            let filteredTasks = response.tasks || [];

            // Filter by status if needed
            if (this.selectedFilter === 'pending') {
                filteredTasks = filteredTasks.filter(t => t.status !== 'completed');
            } else if (this.selectedFilter === 'completed') {
                filteredTasks = filteredTasks.filter(t => t.status === 'completed');
            }

            this.tasks = filteredTasks.map(task => this.formatTask(task, response.importedTasks));
            
            // Load total imported count from database
            this.loadTotalImportedCount();
        } catch (error) {
            this.showToastMessage('Failed to load tasks: ' + this.getErrorMessage(error), 'error');
            this.tasks = [];
        } finally {
            this.isLoading = false;
        }
    }
    
    /**
     * Load total imported task count from database
     * This queries the total count of Task records imported from task providers
     */
    async loadTotalImportedCount() {
        try {
            const count = await getTotalImportedTaskCount();
            this.totalImportedCount = count || 0;
        } catch (error) {
            // Silent fail - use page count as fallback
            console.error('Error loading total imported count:', error);
        }
    }

    formatTask(task, importedMap) {
        const isImported = task.isImported || (importedMap && importedMap[task.taskId]);

        // Generate initials and avatar
        const initials = this.getInitials(task.title);
        const avatarStyle = `background: ${this.getAvatarGradient(task.title)}`;

        // Build row class
        let rowClass = 'task-row';
        if (isImported) rowClass += ' imported';
        if (task.status === 'completed') rowClass += ' completed';

        // Format due date
        let formattedDueDate = '';
        let isOverdue = false;
        let dueDateClass = 'due-date';
        if (task.dueDateTime) {
            const dueDate = new Date(task.dueDateTime);
            const today = new Date();
            today.setHours(0, 0, 0, 0);

            if (dueDate < today && task.status !== 'completed') {
                isOverdue = true;
                dueDateClass = 'due-date overdue';
            }

            formattedDueDate = dueDate.toLocaleDateString('en-US', {
                weekday: 'short',
                month: 'short',
                day: 'numeric'
            });
        }

        // Priority class
        const priorityClass = 'badge priority-' + (task.importance || 'normal').toLowerCase();

        // Linked record badge (same style as calendarEventSelector)
        let linkedBadgeLabel = null;
        let linkedBadgeClass = 'badge linked';
        let linkedRecordUrl = null;
        if (task.linkedRecordName) {
            linkedBadgeLabel = task.linkedRecordName;
            // Set badge class based on record type
            const recordType = (task.linkedRecordType || '').toLowerCase();
            if (recordType === 'contact') {
                linkedBadgeClass = 'badge linked-contact';
            } else if (recordType === 'lead') {
                linkedBadgeClass = 'badge linked-lead';
            } else if (recordType === 'account') {
                linkedBadgeClass = 'badge linked-account';
            } else if (recordType === 'opportunity') {
                linkedBadgeClass = 'badge linked-opportunity';
            } else if (recordType === 'task') {
                linkedBadgeClass = 'badge linked-task';
            }
            // Build URL to the record
            if (task.linkedRecordId) {
                linkedRecordUrl = '/' + task.linkedRecordId;
            }
        }

        return {
            ...task,
            selected: false,
            isImported: isImported,
            initials: initials,
            avatarStyle: avatarStyle,
            rowClass: rowClass,
            formattedDueDate: formattedDueDate,
            hasDueDate: !!task.dueDateTime,
            isOverdue: isOverdue,
            dueDateClass: dueDateClass,
            priorityClass: priorityClass,
            isHighPriority: task.importance === 'high',
            compositeId: task.listId + '::' + task.taskId,
            linkedBadgeLabel: linkedBadgeLabel,
            linkedBadgeClass: linkedBadgeClass,
            linkedRecordUrl: linkedRecordUrl
        };
    }

    getInitials(title) {
        if (!title) return '?';
        // NO REGEX - simple split by space and filter empty
        const words = title.trim().split(' ').filter(w => w.length > 0);
        if (words.length >= 2) {
            return (words[0].charAt(0) + words[1].charAt(0)).toUpperCase();
        }
        return title.substring(0, 2).toUpperCase();
    }

    getAvatarGradient(title) {
        let hash = 0;
        for (let i = 0; i < (title || '').length; i++) {
            hash = title.charCodeAt(i) + ((hash << 5) - hash);
        }
        return this.gradients[Math.abs(hash) % this.gradients.length];
    }

    handleFilterChange(event) {
        this.selectedFilter = event.currentTarget.dataset.filter;
        this.loadTasks();
    }

    handleListChange(event) {
        this.selectedList = event.target.value;
        this.loadTasks();
    }

    handleSearch(event) {
        this.searchKey = event.target.value;
    }

    handleRefresh() {
        if (this.isTaskAccessible) {
            this.loadTasks();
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

        const taskId = event.target.dataset.taskId;
        const isChecked = event.target.checked;

        // Don't allow selection of imported tasks
        if (event.target.disabled) {
            event.target.checked = false;
            return;
        }

        this.updateTaskSelection(taskId, isChecked);
    }

    handleRowClick(event) {
        // Don't toggle if clicking checkbox (handled by handleCheckboxClick)
        if (event.target.type === 'checkbox') {
            return;
        }

        const taskId = event.currentTarget.dataset.taskId;
        const checkbox = event.currentTarget.querySelector('input[type="checkbox"]');

        // Don't toggle if already imported
        if (checkbox && checkbox.disabled) {
            return;
        }

        // Toggle checkbox state
        const newCheckedState = !checkbox.checked;
        checkbox.checked = newCheckedState;

        this.updateTaskSelection(taskId, newCheckedState);
    }

    /**
     * Common method to update task selection state
     */
    updateTaskSelection(taskId, isSelected) {
        this.tasks = this.tasks.map(task => {
            if (task.taskId === taskId) {
                return { ...task, selected: isSelected };
            }
            return task;
        });
    }

    handleClearSelection() {
        this.tasks = this.tasks.map(task => ({ ...task, selected: false }));
    }

    handleLogoError(event) {
        event.target.style.display = 'none';
    }

    handleViewRecord(event) {
        event.preventDefault();
        event.stopPropagation();
        const recordId = event.currentTarget.dataset.recordId;
        if (recordId) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: recordId,
                    actionName: 'view'
                }
            });
        }
    }

    async handleImportSelected() {
        const selectedTasks = this.tasks.filter(task => task.selected && !task.isImported);

        if (selectedTasks.length === 0) {
            this.showToastMessage('No tasks selected for import', 'warning');
            return;
        }

        this.isImporting = true;
        try {
            const taskIds = selectedTasks.map(task => task.compositeId);
            const result = await importTasks({ taskIds });

            if (result.successCount > 0) {
                let message = `Imported ${result.successCount} task(s)`;

                if (result.duplicateCount > 0) {
                    message += ` (${result.duplicateCount} already existed)`;
                }

                this.showToastMessage(message, 'success');

                // Refresh the list to update imported status
                await this.loadTasks();
            } else if (result.duplicateCount > 0) {
                this.showToastMessage(`${result.duplicateCount} task(s) were already imported`, 'info');
            } else if (result.errors && result.errors.length > 0) {
                this.showToastMessage('Import failed: ' + result.errors[0], 'error');
            }
        } catch (error) {
            this.showToastMessage('Failed to import tasks: ' + this.getErrorMessage(error), 'error');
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

    get totalTasks() {
        return this.tasks ? this.tasks.length : 0;
    }

    get importedCount() {
        // Return total imported count from database (across ALL records, not just current page)
        return this.totalImportedCount;
    }

    get hasTasks() {
        return this.tasks && this.tasks.length > 0;
    }

    get filteredTasks() {
        if (!this.tasks) return [];
        if (!this.searchKey) return this.tasks;
        const searchLower = this.searchKey.toLowerCase();
        return this.tasks.filter(task =>
            (task.title && task.title.toLowerCase().includes(searchLower)) ||
            (task.listName && task.listName.toLowerCase().includes(searchLower))
        );
    }

    get hasSelection() {
        return this.tasks && this.tasks.some(task => task.selected && !task.isImported);
    }

    get selectedCount() {
        return this.tasks ? this.tasks.filter(task => task.selected && !task.isImported).length : 0;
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
    get pendingFilterClass() {
        return this.selectedFilter === 'pending' ? 'active' : '';
    }

    get allFilterClass() {
        return this.selectedFilter === 'all' ? 'active' : '';
    }

    get completedFilterClass() {
        return this.selectedFilter === 'completed' ? 'active' : '';
    }

    get listOptions() {
        const options = [{ label: 'All Lists', value: 'all' }];
        if (this.taskLists) {
            for (const list of this.taskLists) {
                options.push({ label: list.displayName, value: list.listId });
            }
        }
        return options;
    }

    get notAccessibleMessage() {
        if (this.selectedProvider === 'GOOGLE_TASKS') {
            return 'Google Tasks access is not available. Please ensure the tasks.readonly scope is granted in your Google OAuth configuration.';
        }
        return 'Microsoft To-Do access is not available. Please ensure the Tasks.Read permission is granted in your Microsoft 365 / Azure AD configuration.';
    }

    // Provider switch getters
    get googleSwitchClass() {
        return 'provider-btn' + (this.selectedProvider === 'GOOGLE_TASKS' ? ' active' : '');
    }

    get outlookSwitchClass() {
        return 'provider-btn' + (this.selectedProvider === 'MICROSOFT_GRAPH' ? ' active' : '');
    }

    get showProviderSwitch() {
        return true;
    }

    get taskTitle() {
        return this.userEmail || (this.selectedProvider === 'GOOGLE_TASKS' ? 'Google Tasks' : 'Outlook Tasks');
    }

    handleProviderSwitch(event) {
        const provider = event.currentTarget.dataset.provider;
        if (provider && provider !== this.selectedProvider) {
            this.selectedProvider = provider;
            this.tasks = [];
            this.taskLists = [];
            // Always call checkAccess - it will handle both providers appropriately
            this.checkAccess();
        }
    }
}
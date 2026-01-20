import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import checkConnectionStatus from '@salesforce/apex/AIWorkspaceAuthController.checkConnectionStatus';
import getAuthorizationUrl from '@salesforce/apex/AIWorkspaceAuthController.getAuthorizationUrl';
import disconnectAccount from '@salesforce/apex/AIWorkspaceAuthController.disconnectAccount';
import getOutlookUserProfile from '@salesforce/apex/AIWorkspaceAuthController.getOutlookUserProfile';
import getGmailUserProfile from '@salesforce/apex/AIWorkspaceAuthController.getGmailUserProfile';

export default class AiWorkspaceAuthenticator extends LightningElement {
    selectedProvider = 'Outlook';
    
    // Outlook state
    outlookConnected = false;
    isLoadingOutlook = true;
    outlookEmail = '';
    outlookDisplayName = '';
    outlookJobTitle = '';
    outlookProfileError = '';
    showOutlookProfile = false;
    
    // Gmail state
    gmailConnected = false;
    isLoadingGmail = true;
    gmailEmail = '';
    gmailDisplayName = '';
    gmailProfileError = '';
    showGmailProfile = false;
    
    /**
     * Component lifecycle hook - called when component is inserted into DOM
     */
    connectedCallback() {
        this.checkOutlookConnection();
        this.checkGmailConnection();
    }
    
    /**
     * Handle tab selection
     */
    handleProviderSelect(event) {
        this.selectedProvider = event.target.value;
    }
    
    /**
     * Check Outlook connection status
     */
    checkOutlookConnection() {
        this.isLoadingOutlook = true;
        
        checkConnectionStatus({ provider: 'Outlook' })
            .then(data => {
                this.isLoadingOutlook = false;
                this.outlookConnected = data.isConnected;
                
                if (this.outlookConnected) {
                    this.fetchOutlookProfile();
                }
            })
            .catch(error => {
                this.isLoadingOutlook = false;
                this.showToast('Error', this.getErrorMessage(error), 'error');
            });
    }
    
    /**
     * Check Gmail connection status
     */
    checkGmailConnection() {
        this.isLoadingGmail = true;
        
        checkConnectionStatus({ provider: 'Gmail' })
            .then(data => {
                this.isLoadingGmail = false;
                this.gmailConnected = data.isConnected;
                
                if (this.gmailConnected) {
                    this.fetchGmailProfile();
                }
            })
            .catch(error => {
                this.isLoadingGmail = false;
                this.showToast('Error', this.getErrorMessage(error), 'error');
            });
    }
    
    /**
     * Fetch Outlook user profile
     */
    fetchOutlookProfile() {
        getOutlookUserProfile()
            .then(profile => {
                if (profile.isSuccess) {
                    this.outlookEmail = profile.email || '';
                    this.outlookDisplayName = profile.displayName || '';
                    this.outlookJobTitle = profile.jobTitle || '';
                    this.showOutlookProfile = true;
                    this.outlookProfileError = '';
                } else {
                    this.outlookProfileError = profile.errorMessage;
                    this.showOutlookProfile = false;
                    
                    if (profile.isTokenExpired) {
                        this.showToast('Warning', 'Your Outlook connection has expired. Please reconnect.', 'warning');
                    }
                }
            })
            .catch(error => {
                this.showOutlookProfile = false;
                this.outlookProfileError = this.getErrorMessage(error);
            });
    }
    
    /**
     * Fetch Gmail user profile
     */
    fetchGmailProfile() {
        getGmailUserProfile()
            .then(profile => {
                if (profile.isSuccess) {
                    this.gmailEmail = profile.email || '';
                    this.gmailDisplayName = profile.displayName || '';
                    this.showGmailProfile = true;
                    this.gmailProfileError = '';
                } else {
                    this.gmailProfileError = profile.errorMessage;
                    this.showGmailProfile = false;
                    
                    if (profile.isTokenExpired) {
                        this.showToast('Warning', 'Your Gmail connection has expired. Please reconnect.', 'warning');
                    }
                }
            })
            .catch(error => {
                this.showGmailProfile = false;
                this.gmailProfileError = this.getErrorMessage(error);
            });
    }
    
    /**
     * Handle Outlook Connect button
     */
    handleOutlookConnect() {
        this.navigateToOAuth('Outlook');
    }
    
    /**
     * Handle Outlook Reconnect button
     */
    handleOutlookReconnect() {
        this.navigateToOAuth('Outlook');
    }
    
    /**
     * Handle Outlook Disconnect button
     */
    handleOutlookDisconnect() {
        this.isLoadingOutlook = true;
        
        disconnectAccount({ provider: 'Outlook' })
            .then(result => {
                this.isLoadingOutlook = false;
                
                if (result.isSuccess) {
                    this.outlookConnected = false;
                    this.outlookEmail = '';
                    this.outlookDisplayName = '';
                    this.outlookJobTitle = '';
                    this.showOutlookProfile = false;
                    this.outlookProfileError = '';
                    this.showToast('Success', result.message, 'success');
                } else {
                    this.showToast('Error', result.message, 'error');
                }
            })
            .catch(error => {
                this.isLoadingOutlook = false;
                this.showToast('Error', this.getErrorMessage(error), 'error');
            });
    }
    
    /**
     * Handle Gmail Connect button
     */
    handleGmailConnect() {
        this.navigateToOAuth('Gmail');
    }
    
    /**
     * Handle Gmail Reconnect button
     */
    handleGmailReconnect() {
        this.navigateToOAuth('Gmail');
    }
    
    /**
     * Handle Gmail Disconnect button
     */
    handleGmailDisconnect() {
        this.isLoadingGmail = true;
        
        disconnectAccount({ provider: 'Gmail' })
            .then(result => {
                this.isLoadingGmail = false;
                
                if (result.isSuccess) {
                    this.gmailConnected = false;
                    this.gmailEmail = '';
                    this.gmailDisplayName = '';
                    this.showGmailProfile = false;
                    this.gmailProfileError = '';
                    this.showToast('Success', result.message, 'success');
                } else {
                    this.showToast('Error', result.message, 'error');
                }
            })
            .catch(error => {
                this.isLoadingGmail = false;
                this.showToast('Error', this.getErrorMessage(error), 'error');
            });
    }
    
    /**
     * Navigate to OAuth VF page
     */
    navigateToOAuth(provider) {
        if (provider === 'Outlook') {
            this.isLoadingOutlook = true;
        } else if (provider === 'Gmail') {
            this.isLoadingGmail = true;
        }
        
        getAuthorizationUrl({ provider: provider })
            .then(url => {
                // Navigate to the VF page
                window.location.href = url;
            })
            .catch(error => {
                if (provider === 'Outlook') {
                    this.isLoadingOutlook = false;
                } else if (provider === 'Gmail') {
                    this.isLoadingGmail = false;
                }
                this.showToast('Error', this.getErrorMessage(error), 'error');
            });
    }
    
    /**
     * Extract error message from error object
     */
    getErrorMessage(error) {
        if (error.body && error.body.message) {
            return error.body.message;
        } else if (error.message) {
            return error.message;
        } else if (typeof error === 'string') {
            return error;
        }
        return 'An unknown error occurred';
    }
    
    /**
     * Show toast notification
     */
    showToast(title, message, variant) {
        const event = new ShowToastEvent({
            title: title,
            message: message,
            variant: variant
        });
        this.dispatchEvent(event);
    }
}
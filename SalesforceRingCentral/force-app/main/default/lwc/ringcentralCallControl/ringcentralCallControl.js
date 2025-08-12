import { LightningElement, api, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord } from 'lightning/uiRecordApi';
import initiateCall from '@salesforce/apex/CallControlService.initiateCall';
import holdCall from '@salesforce/apex/CallControlService.holdCall';
import unholdCall from '@salesforce/apex/CallControlService.unholdCall';
import transferCall from '@salesforce/apex/CallControlService.transferCall';
import hangupCall from '@salesforce/apex/CallControlService.hangupCall';
import getCallStatus from '@salesforce/apex/CallControlService.getCallStatus';

export default class RingcentralCallControl extends LightningElement {
    @api recordId;
    @api phoneField = 'Phone'; // Default phone field
    
    @track currentCall = null;
    @track isCallActive = false;
    @track callDuration = 0;
    @track isOnHold = false;
    @track showTransferModal = false;
    @track transferNumber = '';
    @track phoneNumber = '';
    @track callStatus = 'Ready';
    @track isLoading = false;
    
    callTimer;
    statusTimer;
    
    @wire(getRecord, { recordId: '$recordId', fields: ['Contact.Phone', 'Lead.Phone', 'Account.Phone'] })
    recordData({ error, data }) {
        if (data) {
            // Extract phone number based on record type
            const recordPrefix = this.recordId ? this.recordId.substring(0, 3) : '';
            if (recordPrefix === '003') { // Contact
                this.phoneNumber = data.fields.Phone?.value;
            } else if (recordPrefix === '00Q') { // Lead  
                this.phoneNumber = data.fields.Phone?.value;
            } else if (recordPrefix === '001') { // Account
                this.phoneNumber = data.fields.Phone?.value;
            }
        } else if (error) {
            console.error('Error fetching record data:', error);
        }
    }
    
    get hasPhoneNumber() {
        return !!this.phoneNumber;
    }
    
    get callButtonLabel() {
        if (this.isCallActive) {
            return 'End Call';
        }
        return this.hasPhoneNumber ? `Call ${this.phoneNumber}` : 'No Phone Number';
    }
    
    get holdButtonLabel() {
        return this.isOnHold ? 'Unhold' : 'Hold';
    }
    
    get callButtonVariant() {
        return this.isCallActive ? 'destructive' : 'brand';
    }
    
    get callButtonIcon() {
        return this.isCallActive ? 'utility:end_call' : 'utility:call';
    }
    
    get holdButtonIcon() {
        return this.isOnHold ? 'utility:play' : 'utility:pause';
    }
    
    get formattedDuration() {
        const minutes = Math.floor(this.callDuration / 60);
        const seconds = this.callDuration % 60;
        return `${minutes}:${seconds.toString().padStart(2, '0')}`;
    }
    
    get callStatusClass() {
        const baseClass = 'call-status slds-text-body_small slds-m-bottom_x-small';
        if (this.isCallActive) {
            return `${baseClass} slds-text-color_success`;
        } else if (this.callStatus === 'Error') {
            return `${baseClass} slds-text-color_error`;
        }
        return baseClass;
    }
    
    handleClickToDial() {
        if (this.isCallActive) {
            this.endCall();
        } else {
            this.startCall();
        }
    }
    
    async startCall() {
        if (!this.hasPhoneNumber) {
            this.showToast('Error', 'No phone number available for this record', 'error');
            return;
        }
        
        this.isLoading = true;
        this.callStatus = 'Initiating...';
        
        try {
            const result = await initiateCall({ 
                phoneNumber: this.phoneNumber, 
                recordId: this.recordId 
            });
            
            if (result.success) {
                this.currentCall = {
                    sessionId: result.sessionId,
                    callId: result.callId,
                    partyId: result.partyId,
                    startTime: new Date()
                };
                this.isCallActive = true;
                this.callStatus = 'Connected';
                this.startCallTimer();
                this.startStatusMonitoring();
                
                this.showToast('Success', 'Call initiated successfully', 'success');
            } else {
                this.callStatus = 'Error';
                this.showToast('Error', result.message || 'Failed to initiate call', 'error');
            }
        } catch (error) {
            this.callStatus = 'Error';
            this.showToast('Error', 'Call initiation failed: ' + error.body?.message, 'error');
        } finally {
            this.isLoading = false;
        }
    }
    
    async handleHoldCall() {
        if (!this.currentCall) return;
        
        this.isLoading = true;
        
        try {
            let success;
            if (this.isOnHold) {
                success = await unholdCall({
                    sessionId: this.currentCall.sessionId,
                    partyId: this.currentCall.partyId
                });
            } else {
                success = await holdCall({
                    sessionId: this.currentCall.sessionId,
                    partyId: this.currentCall.partyId
                });
            }
            
            if (success) {
                this.isOnHold = !this.isOnHold;
                this.callStatus = this.isOnHold ? 'On Hold' : 'Connected';
                this.showToast('Success', 
                    this.isOnHold ? 'Call placed on hold' : 'Call resumed', 
                    'success');
            } else {
                this.showToast('Error', 'Failed to hold/unhold call', 'error');
            }
        } catch (error) {
            this.showToast('Error', 'Hold operation failed', 'error');
        } finally {
            this.isLoading = false;
        }
    }
    
    handleTransferCall() {
        this.showTransferModal = true;
    }
    
    async confirmTransfer() {
        if (!this.transferNumber.trim()) {
            this.showToast('Warning', 'Please enter a transfer number', 'warning');
            return;
        }
        
        this.isLoading = true;
        
        try {
            const success = await transferCall({
                sessionId: this.currentCall.sessionId,
                partyId: this.currentCall.partyId,
                transferNumber: this.transferNumber
            });
            
            if (success) {
                this.endCall();
                this.showToast('Success', 'Call transferred successfully', 'success');
            } else {
                this.showToast('Error', 'Failed to transfer call', 'error');
            }
        } catch (error) {
            this.showToast('Error', 'Transfer failed', 'error');
        } finally {
            this.isLoading = false;
            this.closeTransferModal();
        }
    }
    
    async endCall() {
        if (!this.currentCall) return;
        
        this.isLoading = true;
        this.callStatus = 'Ending...';
        
        try {
            const success = await hangupCall({
                sessionId: this.currentCall.sessionId,
                partyId: this.currentCall.partyId
            });
            
            if (success) {
                this.callStatus = 'Call Ended';
                this.showToast('Success', 'Call ended', 'success');
            }
        } catch (error) {
            this.showToast('Error', 'Failed to end call', 'error');
        } finally {
            this.resetCallState();
            this.isLoading = false;
        }
    }
    
    resetCallState() {
        this.isCallActive = false;
        this.currentCall = null;
        this.callDuration = 0;
        this.isOnHold = false;
        this.callStatus = 'Ready';
        this.clearCallTimer();
        this.clearStatusTimer();
    }
    
    startCallTimer() {
        this.callTimer = setInterval(() => {
            if (this.currentCall?.startTime) {
                const now = new Date();
                const elapsed = Math.floor((now - this.currentCall.startTime) / 1000);
                this.callDuration = elapsed;
            }
        }, 1000);
    }
    
    clearCallTimer() {
        if (this.callTimer) {
            clearInterval(this.callTimer);
            this.callTimer = null;
        }
    }
    
    startStatusMonitoring() {
        this.statusTimer = setInterval(async () => {
            if (this.currentCall?.sessionId) {
                try {
                    const status = await getCallStatus({ sessionId: this.currentCall.sessionId });
                    if (status && status.status) {
                        if (status.status === 'Disconnected' || status.status === 'Finished') {
                            this.callStatus = 'Call Ended';
                            this.resetCallState();
                        } else {
                            this.callStatus = status.status;
                        }
                    }
                } catch (error) {
                    console.error('Status check failed:', error);
                }
            }
        }, 5000); // Check every 5 seconds
    }
    
    clearStatusTimer() {
        if (this.statusTimer) {
            clearInterval(this.statusTimer);
            this.statusTimer = null;
        }
    }
    
    handleTransferNumberChange(event) {
        this.transferNumber = event.target.value;
    }
    
    closeTransferModal() {
        this.showTransferModal = false;
        this.transferNumber = '';
    }
    
    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
    
    disconnectedCallback() {
        this.clearCallTimer();
        this.clearStatusTimer();
    }
}
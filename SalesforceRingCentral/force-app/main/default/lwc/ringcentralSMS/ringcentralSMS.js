import { LightningElement, api, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import sendSMS from '@salesforce/apex/SMSService.sendSMS';
import getConversationHistory from '@salesforce/apex/SMSService.getConversationHistory';
import getSMSTemplates from '@salesforce/apex/SMSService.getSMSTemplates';
import markMessagesAsRead from '@salesforce/apex/SMSService.markMessagesAsRead';

export default class RingcentralSMS extends LightningElement {
    @api recordId;
    @api phoneField = 'Phone';
    
    @track messageText = '';
    @track conversationHistory = [];
    @track isSending = false;
    @track phoneNumber = '';
    @track showTemplates = false;
    @track templates = [];
    @track isLoading = false;
    @track unreadCount = 0;
    
    wiredConversationResult;
    wiredRecordResult;
    
    @wire(getRecord, { recordId: '$recordId', fields: ['Contact.Phone', 'Contact.MobilePhone', 'Lead.Phone', 'Lead.MobilePhone', 'Account.Phone'] })
    wiredRecord(result) {
        this.wiredRecordResult = result;
        if (result.data) {
            const recordPrefix = this.recordId ? this.recordId.substring(0, 3) : '';
            if (recordPrefix === '003') { // Contact
                this.phoneNumber = result.data.fields.Phone?.value || result.data.fields.MobilePhone?.value;
            } else if (recordPrefix === '00Q') { // Lead  
                this.phoneNumber = result.data.fields.Phone?.value || result.data.fields.MobilePhone?.value;
            } else if (recordPrefix === '001') { // Account
                this.phoneNumber = result.data.fields.Phone?.value;
            }
            
            if (this.phoneNumber) {
                this.loadConversationHistory();
            }
        } else if (result.error) {
            console.error('Error fetching record data:', result.error);
        }
    }
    
    @wire(getSMSTemplates)
    wiredTemplates({ error, data }) {
        if (data) {
            this.templates = data;
        } else if (error) {
            console.error('Error loading SMS templates:', error);
        }
    }
    
    get hasPhoneNumber() {
        return !!this.phoneNumber;
    }
    
    get isDisabled() {
        return this.isSending || !this.messageText.trim() || !this.hasPhoneNumber;
    }
    
    get characterCount() {
        return this.messageText.length;
    }
    
    get characterCountClass() {
        const count = this.characterCount;
        if (count > 1500) return 'slds-text-color_error';
        if (count > 1200) return 'slds-text-color_warning';
        return 'slds-text-color_weak';
    }
    
    get sortedMessages() {
        return [...this.conversationHistory].sort((a, b) => 
            new Date(a.Sent_DateTime__c) - new Date(b.Sent_DateTime__c)
        );
    }
    
    get conversationTitle() {
        if (this.phoneNumber) {
            return `SMS Conversation with ${this.phoneNumber}`;
        }
        return 'SMS Conversation';
    }
    
    async loadConversationHistory() {
        if (!this.recordId || !this.phoneNumber) return;
        
        this.isLoading = true;
        try {
            const result = await getConversationHistory({
                recordId: this.recordId,
                phoneNumber: this.phoneNumber,
                limitCount: 50
            });
            
            if (result && result.messages) {
                this.conversationHistory = result.messages.map(msg => ({
                    ...msg,
                    isOutbound: msg.Direction__c === 'Outbound',
                    formattedTime: this.formatDateTime(msg.Sent_DateTime__c),
                    messageClass: msg.Direction__c === 'Outbound' ? 'outbound-message' : 'inbound-message'
                }));
                
                this.unreadCount = this.conversationHistory.filter(
                    msg => msg.Direction__c === 'Inbound' && msg.Message_Status__c !== 'Read'
                ).length;
                
                // Mark inbound messages as read
                this.markInboundMessagesAsRead();
                
                // Scroll to bottom after loading
                setTimeout(() => {
                    this.scrollToBottom();
                }, 100);
            }
        } catch (error) {
            console.error('Error loading conversation history:', error);
            this.showToast('Error', 'Failed to load conversation history', 'error');
        } finally {
            this.isLoading = false;
        }
    }
    
    async markInboundMessagesAsRead() {
        const unreadInbound = this.conversationHistory.filter(
            msg => msg.Direction__c === 'Inbound' && msg.Message_Status__c !== 'Read'
        );
        
        if (unreadInbound.length > 0) {
            try {
                const messageIds = unreadInbound.map(msg => msg.Id);
                await markMessagesAsRead({ messageIds });
                
                // Update local status
                this.conversationHistory = this.conversationHistory.map(msg => {
                    if (messageIds.includes(msg.Id)) {
                        return { ...msg, Message_Status__c: 'Read' };
                    }
                    return msg;
                });
                
                this.unreadCount = 0;
            } catch (error) {
                console.error('Error marking messages as read:', error);
            }
        }
    }
    
    handleMessageChange(event) {
        this.messageText = event.target.value;
    }
    
    async handleSendMessage() {
        if (!this.messageText.trim()) {
            this.showToast('Warning', 'Please enter a message', 'warning');
            return;
        }
        
        if (!this.hasPhoneNumber) {
            this.showToast('Error', 'No phone number available for this record', 'error');
            return;
        }
        
        this.isSending = true;
        
        try {
            const result = await sendSMS({
                toNumber: this.phoneNumber,
                messageBody: this.messageText,
                recordId: this.recordId
            });
            
            if (result.success) {
                this.messageText = '';
                this.showToast('Success', 'Message sent successfully', 'success');
                
                // Add the message to local conversation immediately for better UX
                const newMessage = {
                    Id: 'temp-' + Date.now(),
                    Message_Body__c: this.messageText,
                    Direction__c: 'Outbound',
                    Sent_DateTime__c: new Date().toISOString(),
                    Message_Status__c: 'Sent',
                    isOutbound: true,
                    formattedTime: 'Just now',
                    messageClass: 'outbound-message'
                };
                
                this.conversationHistory = [...this.conversationHistory, newMessage];
                
                // Reload conversation history to get the actual record
                setTimeout(() => {
                    this.loadConversationHistory();
                }, 2000);
                
                // Scroll to bottom
                setTimeout(() => {
                    this.scrollToBottom();
                }, 100);
                
            } else {
                this.showToast('Error', result.message || 'Failed to send message', 'error');
            }
        } catch (error) {
            this.showToast('Error', 'Failed to send message: ' + error.body?.message, 'error');
        } finally {
            this.isSending = false;
        }
    }
    
    handleKeyPress(event) {
        if (event.key === 'Enter' && !event.shiftKey) {
            event.preventDefault();
            this.handleSendMessage();
        }
    }
    
    handleTemplateClick() {
        this.showTemplates = !this.showTemplates;
    }
    
    handleTemplateSelect(event) {
        const templateBody = event.target.dataset.template;
        this.messageText = templateBody;
        this.showTemplates = false;
        
        // Focus on the message input
        const textArea = this.template.querySelector('lightning-textarea');
        if (textArea) {
            textArea.focus();
        }
    }
    
    handleRefresh() {
        this.loadConversationHistory();
    }
    
    scrollToBottom() {
        const messagesContainer = this.template.querySelector('.messages-container');
        if (messagesContainer) {
            messagesContainer.scrollTop = messagesContainer.scrollHeight;
        }
    }
    
    formatDateTime(dateTimeString) {
        if (!dateTimeString) return '';
        
        const date = new Date(dateTimeString);
        const now = new Date();
        const diffInMinutes = Math.floor((now - date) / (1000 * 60));
        
        if (diffInMinutes < 1) return 'Just now';
        if (diffInMinutes < 60) return `${diffInMinutes}m ago`;
        if (diffInMinutes < 1440) return `${Math.floor(diffInMinutes / 60)}h ago`;
        
        // More than a day ago, show date and time
        return date.toLocaleDateString() + ' ' + date.toLocaleTimeString([], {hour: '2-digit', minute:'2-digit'});
    }
    
    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
    
    connectedCallback() {
        if (this.recordId && this.phoneNumber) {
            this.loadConversationHistory();
        }
    }
}
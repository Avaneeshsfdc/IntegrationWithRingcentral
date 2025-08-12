public class SMSService {
    
    public class SMSResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String messageId;
        @AuraEnabled public String message;
        @AuraEnabled public String status;
    }
    
    public class ConversationThread {
        @AuraEnabled public String threadId;
        @AuraEnabled public List<RC_SMS_Message__c> messages;
        @AuraEnabled public Integer totalCount;
        @AuraEnabled public String lastMessageTime;
    }
    
    @AuraEnabled
    public static SMSResult sendSMS(String toNumber, String messageBody, String recordId) {
        try {
            if (String.isBlank(messageBody) || messageBody.length() > 1600) {
                SMSResult result = new SMSResult();
                result.success = false;
                result.message = 'Message body is required and must be less than 1600 characters';
                return result;
            }
            
            Map<String, Object> smsData = new Map<String, Object>{
                'from' => getUserPhoneNumber(),
                'to' => new List<Map<String, Object>>{
                    new Map<String, Object>{'phoneNumber' => formatPhoneNumber(toNumber)}
                },
                'text' => messageBody
            };
            
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/extension/~/sms', 
                'POST', 
                smsData
            );
            
            SMSResult result = new SMSResult();
            
            if (response.success && response.data != null) {
                result.success = true;
                result.messageId = String.valueOf(response.data.get('id'));
                result.status = (String) response.data.get('messageStatus');
                
                createSMSRecord(toNumber, messageBody, recordId, result.messageId, 'Outbound');
                
            } else {
                result.success = false;
                result.message = response.message;
            }
            
            return result;
            
        } catch (Exception e) {
            SMSResult result = new SMSResult();
            result.success = false;
            result.message = 'SMS send failed: ' + e.getMessage();
            return result;
        }
    }
    
    @AuraEnabled
    public static SMSResult sendMMS(String toNumber, String messageBody, String recordId, List<String> attachmentIds) {
        try {
            List<Map<String, Object>> attachments = new List<Map<String, Object>>();
            
            if (attachmentIds != null && !attachmentIds.isEmpty()) {
                for (String attachmentId : attachmentIds) {
                    ContentVersion cv = getContentVersion(attachmentId);
                    if (cv != null) {
                        attachments.add(new Map<String, Object>{
                            'fileName' => cv.Title + '.' + cv.FileExtension,
                            'contentType' => 'application/octet-stream',
                            'content' => EncodingUtil.base64Encode(cv.VersionData)
                        });
                    }
                }
            }
            
            Map<String, Object> mmsData = new Map<String, Object>{
                'from' => getUserPhoneNumber(),
                'to' => new List<Map<String, Object>>{
                    new Map<String, Object>{'phoneNumber' => formatPhoneNumber(toNumber)}
                },
                'text' => messageBody,
                'attachments' => attachments
            };
            
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/extension/~/mms', 
                'POST', 
                mmsData
            );
            
            SMSResult result = new SMSResult();
            
            if (response.success && response.data != null) {
                result.success = true;
                result.messageId = String.valueOf(response.data.get('id'));
                result.status = (String) response.data.get('messageStatus');
                
                createSMSRecord(toNumber, messageBody, recordId, result.messageId, 'Outbound', true);
                
            } else {
                result.success = false;
                result.message = response.message;
            }
            
            return result;
            
        } catch (Exception e) {
            SMSResult result = new SMSResult();
            result.success = false;
            result.message = 'MMS send failed: ' + e.getMessage();
            return result;
        }
    }
    
    @AuraEnabled(cacheable=true)
    public static ConversationThread getConversationHistory(String recordId, String phoneNumber, Integer limitCount) {
        try {
            ConversationThread thread = new ConversationThread();
            thread.threadId = generateThreadId(recordId, phoneNumber);
            
            String query = 'SELECT Id, From_Number__c, To_Number__c, Message_Body__c, ' +
                          'Sent_DateTime__c, Direction__c, Message_Status__c, Has_Attachments__c, ' +
                          'Thread_ID__c FROM RC_SMS_Message__c WHERE ';
            
            String recordPrefix = String.valueOf(recordId).substring(0, 3);
            if (recordPrefix == '003') {
                query += 'Contact__c = :recordId';
            } else if (recordPrefix == '00Q') {
                query += 'Lead__c = :recordId';
            } else if (recordPrefix == '001') {
                query += 'Account__c = :recordId';
            } else if (recordPrefix == '500') {
                query += 'Case__c = :recordId';
            } else {
                thread.messages = new List<RC_SMS_Message__c>();
                thread.totalCount = 0;
                return thread;
            }
            
            if (String.isNotBlank(phoneNumber)) {
                query += ' AND (From_Number__c = :phoneNumber OR To_Number__c = :phoneNumber)';
            }
            
            query += ' ORDER BY Sent_DateTime__c DESC';
            
            if (limitCount != null && limitCount > 0) {
                query += ' LIMIT :limitCount';
            } else {
                query += ' LIMIT 100';
            }
            
            List<RC_SMS_Message__c> messages = Database.query(query);
            
            messages.sort();
            
            thread.messages = messages;
            thread.totalCount = messages.size();
            
            if (!messages.isEmpty()) {
                thread.lastMessageTime = String.valueOf(messages[messages.size() - 1].Sent_DateTime__c);
            }
            
            return thread;
            
        } catch (Exception e) {
            System.debug('Failed to get conversation history: ' + e.getMessage());
            ConversationThread thread = new ConversationThread();
            thread.messages = new List<RC_SMS_Message__c>();
            thread.totalCount = 0;
            return thread;
        }
    }
    
    @AuraEnabled
    public static List<RC_SMS_Message__c> getUnreadMessages(String recordId) {
        try {
            String query = 'SELECT Id, From_Number__c, To_Number__c, Message_Body__c, ' +
                          'Sent_DateTime__c, Direction__c, Message_Status__c FROM RC_SMS_Message__c WHERE ' +
                          'Direction__c = \'Inbound\' AND Message_Status__c != \'Read\' AND ';
            
            String recordPrefix = String.valueOf(recordId).substring(0, 3);
            if (recordPrefix == '003') {
                query += 'Contact__c = :recordId';
            } else if (recordPrefix == '00Q') {
                query += 'Lead__c = :recordId';
            } else if (recordPrefix == '001') {
                query += 'Account__c = :recordId';
            } else {
                return new List<RC_SMS_Message__c>();
            }
            
            query += ' ORDER BY Sent_DateTime__c DESC LIMIT 20';
            
            return Database.query(query);
            
        } catch (Exception e) {
            System.debug('Failed to get unread messages: ' + e.getMessage());
            return new List<RC_SMS_Message__c>();
        }
    }
    
    @AuraEnabled
    public static Boolean markMessagesAsRead(List<String> messageIds) {
        try {
            List<RC_SMS_Message__c> messages = [
                SELECT Id, Message_Status__c 
                FROM RC_SMS_Message__c 
                WHERE Id IN :messageIds
            ];
            
            for (RC_SMS_Message__c msg : messages) {
                msg.Message_Status__c = 'Read';
            }
            
            update messages;
            return true;
            
        } catch (Exception e) {
            System.debug('Failed to mark messages as read: ' + e.getMessage());
            return false;
        }
    }
    
    @AuraEnabled
    public static List<Map<String, Object>> getSMSTemplates() {
        try {
            List<Map<String, Object>> templates = new List<Map<String, Object>>();
            
            templates.add(new Map<String, Object>{
                'id' => 'template1',
                'name' => 'Follow-up',
                'body' => 'Hi {!Contact.FirstName}, following up on our conversation. Please let me know if you have any questions.'
            });
            
            templates.add(new Map<String, Object>{
                'id' => 'template2',
                'name' => 'Appointment Reminder',
                'body' => 'Hi {!Contact.FirstName}, this is a reminder about your appointment tomorrow at {!Appointment_Time}.'
            });
            
            templates.add(new Map<String, Object>{
                'id' => 'template3',
                'name' => 'Thank You',
                'body' => 'Thank you for your time today, {!Contact.FirstName}. I will send you the information we discussed shortly.'
            });
            
            return templates;
            
        } catch (Exception e) {
            System.debug('Failed to get SMS templates: ' + e.getMessage());
            return new List<Map<String, Object>>();
        }
    }
    
    public static void handleIncomingSMS(Map<String, Object> smsData) {
        try {
            String fromNumber = (String) smsData.get('from');
            String toNumber = (String) smsData.get('to');
            String messageBody = (String) smsData.get('text');
            String messageId = String.valueOf(smsData.get('id'));
            
            String recordId = findRecordByPhoneNumber(fromNumber);
            createSMSRecord(fromNumber, messageBody, recordId, messageId, 'Inbound');
            
            if (String.isNotBlank(recordId)) {
                sendSMSNotification(recordId, fromNumber, messageBody);
            }
            
        } catch (Exception e) {
            System.debug('Failed to handle incoming SMS: ' + e.getMessage());
        }
    }
    
    private static void createSMSRecord(String phoneNumber, String messageBody, String recordId, 
                                       String messageId, String direction) {
        createSMSRecord(phoneNumber, messageBody, recordId, messageId, direction, false);
    }
    
    private static void createSMSRecord(String phoneNumber, String messageBody, String recordId, 
                                       String messageId, String direction, Boolean hasAttachments) {
        try {
            RC_SMS_Message__c smsRecord = new RC_SMS_Message__c();
            smsRecord.RC_Message_ID__c = messageId;
            smsRecord.Message_Body__c = messageBody;
            smsRecord.Direction__c = direction;
            smsRecord.Sent_DateTime__c = Datetime.now();
            smsRecord.Message_Status__c = direction == 'Outbound' ? 'Sent' : 'Delivered';
            smsRecord.Agent__c = UserInfo.getUserId();
            smsRecord.Has_Attachments__c = hasAttachments;
            
            if (direction == 'Outbound') {
                smsRecord.To_Number__c = formatPhoneNumber(phoneNumber);
                smsRecord.From_Number__c = getUserPhoneNumber();
            } else {
                smsRecord.From_Number__c = formatPhoneNumber(phoneNumber);
                smsRecord.To_Number__c = getUserPhoneNumber();
            }
            
            if (String.isNotBlank(recordId)) {
                String recordPrefix = recordId.substring(0, 3);
                if (recordPrefix == '003') {
                    smsRecord.Contact__c = recordId;
                    smsRecord.Account__c = getContactAccount(recordId);
                } else if (recordPrefix == '00Q') {
                    smsRecord.Lead__c = recordId;
                } else if (recordPrefix == '001') {
                    smsRecord.Account__c = recordId;
                } else if (recordPrefix == '500') {
                    smsRecord.Case__c = recordId;
                }
                
                smsRecord.Thread_ID__c = generateThreadId(recordId, phoneNumber);
            }
            
            insert smsRecord;
            
        } catch (Exception e) {
            System.debug('Failed to create SMS record: ' + e.getMessage());
        }
    }
    
    private static String findRecordByPhoneNumber(String phoneNumber) {
        String formattedNumber = formatPhoneNumber(phoneNumber);
        
        List<Contact> contacts = [
            SELECT Id FROM Contact 
            WHERE Phone = :formattedNumber OR MobilePhone = :formattedNumber 
            LIMIT 1
        ];
        
        if (!contacts.isEmpty()) {
            return contacts[0].Id;
        }
        
        List<Lead> leads = [
            SELECT Id FROM Lead 
            WHERE Phone = :formattedNumber OR MobilePhone = :formattedNumber 
            LIMIT 1
        ];
        
        if (!leads.isEmpty()) {
            return leads[0].Id;
        }
        
        return null;
    }
    
    private static String generateThreadId(String recordId, String phoneNumber) {
        return recordId + '_' + formatPhoneNumber(phoneNumber).replaceAll('[^0-9]', '');
    }
    
    private static void sendSMSNotification(String recordId, String fromNumber, String messageBody) {
        try {
            
        } catch (Exception e) {
            System.debug('Failed to send SMS notification: ' + e.getMessage());
        }
    }
    
    private static String formatPhoneNumber(String phoneNumber) {
        if (String.isBlank(phoneNumber)) {
            return phoneNumber;
        }
        
        String cleaned = phoneNumber.replaceAll('[^0-9+]', '');
        
        if (cleaned.length() == 10) {
            cleaned = '+1' + cleaned;
        } else if (cleaned.length() == 11 && cleaned.startsWith('1')) {
            cleaned = '+' + cleaned;
        } else if (!cleaned.startsWith('+')) {
            cleaned = '+1' + cleaned;
        }
        
        return cleaned;
    }
    
    private static String getUserPhoneNumber() {
        try {
            User currentUser = [SELECT Phone FROM User WHERE Id = :UserInfo.getUserId() LIMIT 1];
            return formatPhoneNumber(currentUser.Phone);
        } catch (Exception e) {
            return '+1234567890';
        }
    }
    
    private static Id getContactAccount(Id contactId) {
        try {
            Contact c = [SELECT AccountId FROM Contact WHERE Id = :contactId LIMIT 1];
            return c.AccountId;
        } catch (Exception e) {
            return null;
        }
    }
    
    private static ContentVersion getContentVersion(String contentDocumentId) {
        try {
            return [
                SELECT Title, FileExtension, VersionData
                FROM ContentVersion 
                WHERE ContentDocumentId = :contentDocumentId 
                AND IsLatest = true 
                LIMIT 1
            ];
        } catch (Exception e) {
            System.debug('Failed to get content version: ' + e.getMessage());
            return null;
        }
    }
}
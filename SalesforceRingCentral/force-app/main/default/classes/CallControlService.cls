public class CallControlService {
    
    public class CallResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String sessionId;
        @AuraEnabled public String message;
        @AuraEnabled public String callId;
        @AuraEnabled public String partyId;
    }
    
    public class CallStatus {
        @AuraEnabled public String status;
        @AuraEnabled public String direction;
        @AuraEnabled public Integer duration;
        @AuraEnabled public String disposition;
    }
    
    @AuraEnabled
    public static CallResult initiateCall(String phoneNumber, String recordId) {
        try {
            Map<String, Object> callData = new Map<String, Object>{
                'phoneNumber' => formatPhoneNumber(phoneNumber),
                'playPrompt' => false
            };
            
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/telephony/call-out', 
                'POST', 
                callData
            );
            
            CallResult result = new CallResult();
            
            if (response.success && response.data != null) {
                result.success = true;
                result.sessionId = (String) response.data.get('sessionId');
                result.callId = (String) response.data.get('id');
                
                Map<String, Object> party = getFirstParty(response.data);
                if (party != null) {
                    result.partyId = (String) party.get('id');
                }
                
                createCallLogRecord(phoneNumber, recordId, result.sessionId, result.callId);
                
            } else {
                result.success = false;
                result.message = response.message;
            }
            
            return result;
            
        } catch (Exception e) {
            CallResult result = new CallResult();
            result.success = false;
            result.message = 'Call initiation failed: ' + e.getMessage();
            return result;
        }
    }
    
    @AuraEnabled
    public static Boolean holdCall(String sessionId, String partyId) {
        try {
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/telephony/sessions/' + sessionId + '/parties/' + partyId + '/hold', 
                'POST', 
                null
            );
            
            if (response.success) {
                updateCallLogStatus(sessionId, 'On Hold');
            }
            
            return response.success;
        } catch (Exception e) {
            System.debug('Hold call failed: ' + e.getMessage());
            return false;
        }
    }
    
    @AuraEnabled
    public static Boolean unholdCall(String sessionId, String partyId) {
        try {
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/telephony/sessions/' + sessionId + '/parties/' + partyId + '/unhold', 
                'POST', 
                null
            );
            
            if (response.success) {
                updateCallLogStatus(sessionId, 'Connected');
            }
            
            return response.success;
        } catch (Exception e) {
            System.debug('Unhold call failed: ' + e.getMessage());
            return false;
        }
    }
    
    @AuraEnabled
    public static Boolean transferCall(String sessionId, String partyId, String transferNumber) {
        try {
            Map<String, Object> transferData = new Map<String, Object>{
                'phoneNumber' => formatPhoneNumber(transferNumber)
            };
            
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/telephony/sessions/' + sessionId + '/parties/' + partyId + '/transfer', 
                'POST', 
                transferData
            );
            
            if (response.success) {
                updateCallLogStatus(sessionId, 'Transferred');
            }
            
            return response.success;
        } catch (Exception e) {
            System.debug('Transfer call failed: ' + e.getMessage());
            return false;
        }
    }
    
    @AuraEnabled
    public static Boolean hangupCall(String sessionId, String partyId) {
        try {
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/telephony/sessions/' + sessionId + '/parties/' + partyId, 
                'DELETE', 
                null
            );
            
            if (response.success) {
                updateCallLogStatus(sessionId, 'Completed');
            }
            
            return response.success;
        } catch (Exception e) {
            System.debug('Hangup call failed: ' + e.getMessage());
            return false;
        }
    }
    
    @AuraEnabled
    public static CallStatus getCallStatus(String sessionId) {
        try {
            RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
                '/account/~/telephony/sessions/' + sessionId, 
                'GET', 
                null
            );
            
            CallStatus status = new CallStatus();
            
            if (response.success && response.data != null) {
                status.status = (String) response.data.get('status');
                status.direction = (String) response.data.get('direction');
                
                Object durationObj = response.data.get('duration');
                if (durationObj instanceof Integer) {
                    status.duration = (Integer) durationObj;
                } else if (durationObj instanceof Long) {
                    status.duration = ((Long) durationObj).intValue();
                }
            }
            
            return status;
            
        } catch (Exception e) {
            System.debug('Get call status failed: ' + e.getMessage());
            return new CallStatus();
        }
    }
    
    @AuraEnabled
    public static List<RC_Call_Log__c> getRecentCalls(Id recordId, Integer limitCount) {
        String query = 'SELECT Id, Name, From_Number__c, To_Number__c, Call_Direction__c, ' +
                      'Call_Status__c, Call_Duration__c, Call_Start_Time__c, Call_End_Time__c, ' +
                      'Disposition__c, Notes__c FROM RC_Call_Log__c WHERE ';
        
        String recordPrefix = String.valueOf(recordId).substring(0, 3);
        if (recordPrefix == '003') {
            query += 'Contact__c = :recordId';
        } else if (recordPrefix == '00Q') {
            query += 'Lead__c = :recordId';
        } else if (recordPrefix == '001') {
            query += 'Account__c = :recordId';
        } else {
            return new List<RC_Call_Log__c>();
        }
        
        query += ' ORDER BY Call_Start_Time__c DESC';
        
        if (limitCount != null && limitCount > 0) {
            query += ' LIMIT :limitCount';
        } else {
            query += ' LIMIT 50';
        }
        
        return Database.query(query);
    }
    
    private static void createCallLogRecord(String phoneNumber, String recordId, String sessionId, String callId) {
        RC_Call_Log__c callLog = new RC_Call_Log__c();
        callLog.RC_Session_ID__c = sessionId;
        callLog.RC_Call_ID__c = callId;
        callLog.To_Number__c = formatPhoneNumber(phoneNumber);
        callLog.From_Number__c = getUserPhoneNumber();
        callLog.Call_Direction__c = 'Outbound';
        callLog.Call_Status__c = 'Initiated';
        callLog.Call_Start_Time__c = Datetime.now();
        callLog.Agent__c = UserInfo.getUserId();
        
        if (String.isNotBlank(recordId)) {
            String recordPrefix = recordId.substring(0, 3);
            if (recordPrefix == '003') {
                callLog.Contact__c = recordId;
                callLog.Account__c = getContactAccount(recordId);
            } else if (recordPrefix == '00Q') {
                callLog.Lead__c = recordId;
            } else if (recordPrefix == '001') {
                callLog.Account__c = recordId;
            } else if (recordPrefix == '500') {
                callLog.Case__c = recordId;
            } else if (recordPrefix == '006') {
                callLog.Opportunity__c = recordId;
                callLog.Account__c = getOpportunityAccount(recordId);
            }
        }
        
        try {
            insert callLog;
        } catch (Exception e) {
            System.debug('Failed to create call log: ' + e.getMessage());
        }
    }
    
    private static void updateCallLogStatus(String sessionId, String status) {
        try {
            List<RC_Call_Log__c> callLogs = [
                SELECT Id, Call_Status__c, Call_End_Time__c 
                FROM RC_Call_Log__c 
                WHERE RC_Session_ID__c = :sessionId 
                LIMIT 1
            ];
            
            if (!callLogs.isEmpty()) {
                RC_Call_Log__c callLog = callLogs[0];
                callLog.Call_Status__c = status;
                
                if (status == 'Completed' || status == 'Transferred') {
                    callLog.Call_End_Time__c = Datetime.now();
                    if (callLog.Call_Start_Time__c != null) {
                        Long duration = (callLog.Call_End_Time__c.getTime() - callLog.Call_Start_Time__c.getTime()) / 1000;
                        callLog.Call_Duration__c = duration.intValue();
                    }
                }
                
                update callLog;
            }
        } catch (Exception e) {
            System.debug('Failed to update call log status: ' + e.getMessage());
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
    
    private static Id getOpportunityAccount(Id opportunityId) {
        try {
            Opportunity opp = [SELECT AccountId FROM Opportunity WHERE Id = :opportunityId LIMIT 1];
            return opp.AccountId;
        } catch (Exception e) {
            return null;
        }
    }
    
    private static Map<String, Object> getFirstParty(Map<String, Object> callData) {
        if (callData == null) return null;
        
        Object partiesObj = callData.get('parties');
        if (partiesObj instanceof List<Object>) {
            List<Object> parties = (List<Object>) partiesObj;
            if (!parties.isEmpty()) {
                return (Map<String, Object>) parties[0];
            }
        }
        
        return null;
    }
}
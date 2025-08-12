// RingCentral Integration Validation Script
// Execute in Developer Console to validate setup

System.debug('=== RingCentral Integration Validation ===');

// 1. Check Configuration
RingCentral_Configuration__c config = RingCentral_Configuration__c.getOrgDefaults();
if (config != null) {
    System.debug('✅ Configuration found');
    System.debug('Server URL: ' + config.RC_Server_URL__c);
    System.debug('Auto Logging: ' + config.Auto_Call_Logging__c);
    System.debug('Client ID configured: ' + (config.RC_Client_ID__c != null));
    System.debug('Client Secret configured: ' + (config.RC_Client_Secret__c != null));
} else {
    System.debug('❌ No configuration found - Please set up Custom Settings');
}

// 2. Test API Connection (if credentials configured)
if (config != null && config.RC_Client_ID__c != null) {
    try {
        RingCentralAPIService.APIResponse response = RingCentralAPIService.getUserInfo();
        System.debug('API Connection: ' + (response.success ? '✅ Success' : '❌ Failed'));
        if (!response.success) {
            System.debug('API Error: ' + response.message);
        }
    } catch (Exception e) {
        System.debug('❌ API Connection Error: ' + e.getMessage());
    }
}

// 3. Check Object Permissions
try {
    RC_Call_Log__c testCallLog = new RC_Call_Log__c();
    System.debug('✅ RC_Call_Log__c object accessible');
} catch (Exception e) {
    System.debug('❌ RC_Call_Log__c access error: ' + e.getMessage());
}

try {
    RC_SMS_Message__c testSMS = new RC_SMS_Message__c();
    System.debug('✅ RC_SMS_Message__c object accessible');
} catch (Exception e) {
    System.debug('❌ RC_SMS_Message__c access error: ' + e.getMessage());
}

// 4. Check Recent Activity
Integer callLogCount = [SELECT COUNT() FROM RC_Call_Log__c WHERE CreatedDate = TODAY];
Integer smsCount = [SELECT COUNT() FROM RC_SMS_Message__c WHERE CreatedDate = TODAY];

System.debug('Today\'s Statistics:');
System.debug('- Call logs created: ' + callLogCount);
System.debug('- SMS messages: ' + smsCount);

// 5. Check Components Deployment
System.debug('=== Component Validation ===');
System.debug('Run this query in Workbench or Data Loader to verify components:');
System.debug('SELECT DeveloperName, ManageableState FROM LightningComponentBundle WHERE DeveloperName LIKE \'ringcentral%\'');

System.debug('=== Validation Complete ===');
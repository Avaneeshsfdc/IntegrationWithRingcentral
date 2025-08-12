@isTest
public class SMSServiceTest {
    
    @TestSetup
    static void setupTestData() {
        // Create test custom settings
        RingCentral_Configuration__c config = new RingCentral_Configuration__c();
        config.SetupOwnerId = UserInfo.getOrganizationId();
        config.RC_Client_ID__c = 'test_client_id';
        config.RC_Client_Secret__c = 'test_client_secret';
        config.RC_Server_URL__c = 'https://platform.devtest.ringcentral.com';
        config.Auto_Call_Logging__c = true;
        config.Default_Call_Disposition__c = 'Follow-up Required';
        insert config;
        
        // Create test Contact
        Contact testContact = new Contact(
            FirstName = 'Test',
            LastName = 'Contact',
            Phone = '+1234567890',
            MobilePhone = '+1234567890'
        );
        insert testContact;
        
        // Create test Lead
        Lead testLead = new Lead(
            FirstName = 'Test',
            LastName = 'Lead',
            Company = 'Test Company',
            Phone = '+1234567890'
        );
        insert testLead;
    }
    
    @isTest
    static void testSendSMSSuccess() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockSMSHttpResponse());
        
        SMSService.SMSResult result = SMSService.sendSMS(
            '+1234567890', 
            'Test message',
            testContact.Id
        );
        
        Test.stopTest();
        
        System.assertEquals(true, result.success, 'SMS should be sent successfully');
        System.assertNotEquals(null, result.messageId, 'Message ID should be provided');
        
        // Verify SMS record was created
        List<RC_SMS_Message__c> smsMessages = [SELECT Id, Contact__c, Direction__c, Message_Body__c FROM RC_SMS_Message__c];
        System.assertEquals(1, smsMessages.size(), 'One SMS record should be created');
        System.assertEquals(testContact.Id, smsMessages[0].Contact__c, 'SMS should link to contact');
        System.assertEquals('Outbound', smsMessages[0].Direction__c, 'Should be outbound SMS');
        System.assertEquals('Test message', smsMessages[0].Message_Body__c, 'Message body should match');
    }
    
    @isTest
    static void testSendSMSWithEmptyMessage() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        
        Test.startTest();
        
        SMSService.SMSResult result = SMSService.sendSMS(
            '+1234567890', 
            '',
            testContact.Id
        );
        
        Test.stopTest();
        
        System.assertEquals(false, result.success, 'SMS should fail with empty message');
        System.assert(result.message.contains('required'), 'Should mention message is required');
    }
    
    @isTest
    static void testSendSMSWithLongMessage() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        String longMessage = 'a'.repeat(1700); // Exceeds 1600 limit
        
        Test.startTest();
        
        SMSService.SMSResult result = SMSService.sendSMS(
            '+1234567890', 
            longMessage,
            testContact.Id
        );
        
        Test.stopTest();
        
        System.assertEquals(false, result.success, 'SMS should fail with long message');
        System.assert(result.message.contains('1600'), 'Should mention character limit');
    }
    
    @isTest
    static void testGetConversationHistory() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        
        // Create test SMS messages
        List<RC_SMS_Message__c> testMessages = new List<RC_SMS_Message__c>();
        
        RC_SMS_Message__c inboundMsg = new RC_SMS_Message__c(
            Contact__c = testContact.Id,
            Direction__c = 'Inbound',
            From_Number__c = '+1234567890',
            To_Number__c = '+1987654321',
            Message_Body__c = 'Inbound test message',
            Sent_DateTime__c = Datetime.now().addMinutes(-10),
            Message_Status__c = 'Delivered'
        );
        testMessages.add(inboundMsg);
        
        RC_SMS_Message__c outboundMsg = new RC_SMS_Message__c(
            Contact__c = testContact.Id,
            Direction__c = 'Outbound',
            From_Number__c = '+1987654321',
            To_Number__c = '+1234567890',
            Message_Body__c = 'Outbound test message',
            Sent_DateTime__c = Datetime.now().addMinutes(-5),
            Message_Status__c = 'Sent'
        );
        testMessages.add(outboundMsg);
        
        insert testMessages;
        
        Test.startTest();
        
        SMSService.ConversationThread conversation = SMSService.getConversationHistory(
            testContact.Id, 
            '+1234567890',
            50
        );
        
        Test.stopTest();
        
        System.assertNotEquals(null, conversation, 'Conversation should be returned');
        System.assertEquals(2, conversation.totalCount, 'Should return 2 messages');
        System.assertEquals(2, conversation.messages.size(), 'Messages list should have 2 items');
    }
    
    @isTest
    static void testGetUnreadMessages() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        
        // Create test unread message
        RC_SMS_Message__c unreadMsg = new RC_SMS_Message__c(
            Contact__c = testContact.Id,
            Direction__c = 'Inbound',
            From_Number__c = '+1234567890',
            Message_Body__c = 'Unread message',
            Sent_DateTime__c = Datetime.now(),
            Message_Status__c = 'Delivered'
        );
        insert unreadMsg;
        
        Test.startTest();
        
        List<RC_SMS_Message__c> unreadMessages = SMSService.getUnreadMessages(testContact.Id);
        
        Test.stopTest();
        
        System.assertEquals(1, unreadMessages.size(), 'Should return 1 unread message');
        System.assertEquals('Inbound', unreadMessages[0].Direction__c, 'Should be inbound message');
    }
    
    @isTest
    static void testMarkMessagesAsRead() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        
        // Create test unread message
        RC_SMS_Message__c unreadMsg = new RC_SMS_Message__c(
            Contact__c = testContact.Id,
            Direction__c = 'Inbound',
            From_Number__c = '+1234567890',
            Message_Body__c = 'Unread message',
            Message_Status__c = 'Delivered'
        );
        insert unreadMsg;
        
        Test.startTest();
        
        Boolean result = SMSService.markMessagesAsRead(new List<String>{unreadMsg.Id});
        
        Test.stopTest();
        
        System.assertEquals(true, result, 'Mark as read should succeed');
        
        // Verify message is marked as read
        RC_SMS_Message__c updatedMsg = [SELECT Message_Status__c FROM RC_SMS_Message__c WHERE Id = :unreadMsg.Id];
        System.assertEquals('Read', updatedMsg.Message_Status__c, 'Message should be marked as read');
    }
    
    @isTest
    static void testGetSMSTemplates() {
        Test.startTest();
        
        List<Map<String, Object>> templates = SMSService.getSMSTemplates();
        
        Test.stopTest();
        
        System.assert(templates.size() > 0, 'Should return some templates');
        
        // Check first template structure
        Map<String, Object> firstTemplate = templates[0];
        System.assert(firstTemplate.containsKey('id'), 'Template should have id');
        System.assert(firstTemplate.containsKey('name'), 'Template should have name');
        System.assert(firstTemplate.containsKey('body'), 'Template should have body');
    }
    
    @isTest
    static void testHandleIncomingSMS() {
        Test.startTest();
        
        // Create test incoming SMS data
        Map<String, Object> incomingSMSData = new Map<String, Object>{
            'from' => '+1234567890',
            'to' => '+1987654321',
            'text' => 'Incoming SMS test message',
            'id' => 'incoming_msg_123'
        };
        
        SMSService.handleIncomingSMS(incomingSMSData);
        
        Test.stopTest();
        
        // Verify SMS record was created
        List<RC_SMS_Message__c> smsMessages = [SELECT Direction__c, Message_Body__c FROM RC_SMS_Message__c];
        System.assertEquals(1, smsMessages.size(), 'Incoming SMS should create record');
        System.assertEquals('Inbound', smsMessages[0].Direction__c, 'Should be inbound SMS');
        System.assertEquals('Incoming SMS test message', smsMessages[0].Message_Body__c, 'Body should match');
    }
    
    @isTest
    static void testSendSMSError() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockSMSErrorResponse());
        
        SMSService.SMSResult result = SMSService.sendSMS(
            '+1234567890', 
            'Test message',
            null
        );
        
        Test.stopTest();
        
        System.assertEquals(false, result.success, 'SMS should fail');
        System.assertNotEquals(null, result.message, 'Error message should be provided');
    }
    
    // Mock HTTP Response Classes
    public class MockSMSHttpResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            
            if (req.getEndpoint().contains('/oauth/token')) {
                res.setStatusCode(200);
                res.setBody('{"access_token":"mock_access_token","expires_in":3600}');
            } else if (req.getEndpoint().contains('/sms')) {
                res.setStatusCode(200);
                res.setBody('{"id":"sms_123","messageStatus":"Sent"}');
            } else {
                res.setStatusCode(200);
                res.setBody('{"result":"success"}');
            }
            
            return res;
        }
    }
    
    public class MockSMSErrorResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            
            if (req.getEndpoint().contains('/oauth/token')) {
                res.setStatusCode(200);
                res.setBody('{"access_token":"mock_access_token","expires_in":3600}');
            } else {
                res.setStatusCode(400);
                res.setBody('{"message":"Invalid recipient","errorCode":"InvalidRecipient"}');
            }
            
            return res;
        }
    }
}
@isTest
public class CallControlServiceTest {
    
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
        Account testAccount = new Account(Name = 'Test Account', Phone = '+1234567890');
        insert testAccount;
        
        Contact testContact = new Contact(
            FirstName = 'Test',
            LastName = 'Contact',
            Phone = '+1234567890',
            AccountId = testAccount.Id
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
    static void testInitiateCallSuccess() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallHttpResponse());
        
        CallControlService.CallResult result = CallControlService.initiateCall(
            '+1234567890', 
            testContact.Id
        );
        
        Test.stopTest();
        
        System.assertEquals(true, result.success, 'Call initiation should succeed');
        System.assertNotEquals(null, result.sessionId, 'Session ID should be provided');
        System.assertNotEquals(null, result.callId, 'Call ID should be provided');
        
        // Verify call log was created
        List<RC_Call_Log__c> callLogs = [SELECT Id, Contact__c, Call_Direction__c FROM RC_Call_Log__c];
        System.assertEquals(1, callLogs.size(), 'One call log should be created');
        System.assertEquals(testContact.Id, callLogs[0].Contact__c, 'Call log should link to contact');
        System.assertEquals('Outbound', callLogs[0].Call_Direction__c, 'Should be outbound call');
    }
    
    @isTest
    static void testInitiateCallWithLead() {
        Lead testLead = [SELECT Id FROM Lead LIMIT 1];
        
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallHttpResponse());
        
        CallControlService.CallResult result = CallControlService.initiateCall(
            '+1234567890', 
            testLead.Id
        );
        
        Test.stopTest();
        
        System.assertEquals(true, result.success, 'Call initiation should succeed');
        
        // Verify call log was created with Lead
        List<RC_Call_Log__c> callLogs = [SELECT Id, Lead__c FROM RC_Call_Log__c];
        System.assertEquals(1, callLogs.size(), 'One call log should be created');
        System.assertEquals(testLead.Id, callLogs[0].Lead__c, 'Call log should link to lead');
    }
    
    @isTest
    static void testHoldCall() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallHttpResponse());
        
        Boolean result = CallControlService.holdCall('test-session-123', 'test-party-456');
        
        Test.stopTest();
        
        System.assertEquals(true, result, 'Hold call should succeed');
    }
    
    @isTest
    static void testUnholdCall() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallHttpResponse());
        
        Boolean result = CallControlService.unholdCall('test-session-123', 'test-party-456');
        
        Test.stopTest();
        
        System.assertEquals(true, result, 'Unhold call should succeed');
    }
    
    @isTest
    static void testTransferCall() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallHttpResponse());
        
        Boolean result = CallControlService.transferCall(
            'test-session-123', 
            'test-party-456', 
            '+1987654321'
        );
        
        Test.stopTest();
        
        System.assertEquals(true, result, 'Transfer call should succeed');
    }
    
    @isTest
    static void testHangupCall() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallHttpResponse());
        
        Boolean result = CallControlService.hangupCall('test-session-123', 'test-party-456');
        
        Test.stopTest();
        
        System.assertEquals(true, result, 'Hangup call should succeed');
    }
    
    @isTest
    static void testGetCallStatus() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallStatusResponse());
        
        CallControlService.CallStatus status = CallControlService.getCallStatus('test-session-123');
        
        Test.stopTest();
        
        System.assertNotEquals(null, status, 'Call status should be returned');
        System.assertEquals('Connected', status.status, 'Status should match mock response');
    }
    
    @isTest
    static void testGetRecentCallsForContact() {
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        
        // Create test call log
        RC_Call_Log__c testCallLog = new RC_Call_Log__c(
            Contact__c = testContact.Id,
            Call_Direction__c = 'Inbound',
            Call_Status__c = 'Completed',
            From_Number__c = '+1234567890',
            Call_Start_Time__c = Datetime.now().addMinutes(-30),
            Call_Duration__c = 180
        );
        insert testCallLog;
        
        Test.startTest();
        
        List<RC_Call_Log__c> recentCalls = CallControlService.getRecentCalls(testContact.Id, 10);
        
        Test.stopTest();
        
        System.assertEquals(1, recentCalls.size(), 'Should return one call log');
        System.assertEquals(testContact.Id, recentCalls[0].Contact__c, 'Should match contact ID');
    }
    
    @isTest
    static void testCallInitiationError() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockCallErrorResponse());
        
        CallControlService.CallResult result = CallControlService.initiateCall(
            '+1234567890', 
            null
        );
        
        Test.stopTest();
        
        System.assertEquals(false, result.success, 'Call should fail');
        System.assertNotEquals(null, result.message, 'Error message should be provided');
    }
    
    // Mock HTTP Response Classes
    public class MockCallHttpResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            
            if (req.getEndpoint().contains('/oauth/token')) {
                res.setStatusCode(200);
                res.setBody('{"access_token":"mock_access_token","expires_in":3600}');
            } else if (req.getEndpoint().contains('/call-out')) {
                res.setStatusCode(201);
                res.setBody('{"sessionId":"test-session-123","id":"test-call-456","parties":[{"id":"test-party-789"}]}');
            } else {
                res.setStatusCode(200);
                res.setBody('{"result":"success"}');
            }
            
            return res;
        }
    }
    
    public class MockCallStatusResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            
            if (req.getEndpoint().contains('/oauth/token')) {
                res.setStatusCode(200);
                res.setBody('{"access_token":"mock_access_token","expires_in":3600}');
            } else {
                res.setStatusCode(200);
                res.setBody('{"status":"Connected","direction":"Outbound","duration":120}');
            }
            
            return res;
        }
    }
    
    public class MockCallErrorResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            
            if (req.getEndpoint().contains('/oauth/token')) {
                res.setStatusCode(200);
                res.setBody('{"access_token":"mock_access_token","expires_in":3600}');
            } else {
                res.setStatusCode(400);
                res.setBody('{"message":"Invalid phone number","errorCode":"InvalidParameter"}');
            }
            
            return res;
        }
    }
}
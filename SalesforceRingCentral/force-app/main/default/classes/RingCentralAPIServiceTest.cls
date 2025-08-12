@isTest
public class RingCentralAPIServiceTest {
    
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
    }
    
    @isTest
    static void testGetAccessToken() {
        Test.startTest();
        
        // Set up mock HTTP response
        Test.setMock(HttpCalloutMock.class, new MockRingCentralHttpResponse());
        
        // Clear any cached token
        RingCentralAPIService.clearToken();
        
        // Test getting access token
        String token = RingCentralAPIService.getAccessToken();
        
        Test.stopTest();
        
        System.assertNotEquals(null, token, 'Access token should not be null');
        System.assertEquals('mock_access_token', token, 'Should return mocked access token');
    }
    
    @isTest
    static void testGetAccessTokenWithoutConfig() {
        Test.startTest();
        
        // Delete the test configuration
        delete [SELECT Id FROM RingCentral_Configuration__c];
        
        // Clear any cached token
        RingCentralAPIService.clearToken();
        
        try {
            String token = RingCentralAPIService.getAccessToken();
            System.assert(false, 'Should have thrown an exception');
        } catch (RingCentralAPIService.RingCentralException e) {
            System.assert(e.getMessage().contains('configuration not found'), 
                         'Should throw configuration error');
        }
        
        Test.stopTest();
    }
    
    @isTest
    static void testMakeAPICallSuccess() {
        Test.startTest();
        
        // Set up mock HTTP response
        Test.setMock(HttpCalloutMock.class, new MockRingCentralHttpResponse());
        
        // Clear any cached token first
        RingCentralAPIService.clearToken();
        
        // Test successful API call
        Map<String, Object> testData = new Map<String, Object>{'test' => 'data'};
        RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
            '/test/endpoint', 
            'POST', 
            testData
        );
        
        Test.stopTest();
        
        System.assertEquals(true, response.success, 'API call should be successful');
        System.assertNotEquals(null, response.data, 'Response data should not be null');
    }
    
    @isTest
    static void testMakeAPICallError() {
        Test.startTest();
        
        // Set up mock HTTP response for error
        Test.setMock(HttpCalloutMock.class, new MockRingCentralHttpErrorResponse());
        
        // Clear any cached token
        RingCentralAPIService.clearToken();
        
        // Test API call with error
        RingCentralAPIService.APIResponse response = RingCentralAPIService.makeAPICall(
            '/test/error', 
            'GET', 
            null
        );
        
        Test.stopTest();
        
        System.assertEquals(false, response.success, 'API call should fail');
        System.assertNotEquals(null, response.message, 'Error message should be provided');
    }
    
    @isTest
    static void testGetUserInfo() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockRingCentralHttpResponse());
        RingCentralAPIService.clearToken();
        
        RingCentralAPIService.APIResponse response = RingCentralAPIService.getUserInfo();
        
        Test.stopTest();
        
        System.assertEquals(true, response.success, 'Get user info should succeed');
    }
    
    @isTest
    static void testGetCallHistory() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockRingCentralHttpResponse());
        RingCentralAPIService.clearToken();
        
        RingCentralAPIService.APIResponse response = RingCentralAPIService.getCallHistory(1, 10);
        
        Test.stopTest();
        
        System.assertEquals(true, response.success, 'Get call history should succeed');
    }
    
    @isTest
    static void testUpdatePresence() {
        Test.startTest();
        
        Test.setMock(HttpCalloutMock.class, new MockRingCentralHttpResponse());
        RingCentralAPIService.clearToken();
        
        RingCentralAPIService.APIResponse response = RingCentralAPIService.updatePresence('Available');
        
        Test.stopTest();
        
        System.assertEquals(true, response.success, 'Update presence should succeed');
    }
    
    // Mock HTTP Response Class
    public class MockRingCentralHttpResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            
            if (req.getEndpoint().contains('/oauth/token')) {
                // Mock token response
                res.setStatusCode(200);
                res.setBody('{"access_token":"mock_access_token","expires_in":3600}');
            } else {
                // Mock successful API response
                res.setStatusCode(200);
                res.setBody('{"result":"success","data":{"mock":"data"}}');
            }
            
            return res;
        }
    }
    
    // Mock HTTP Error Response Class
    public class MockRingCentralHttpErrorResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(400);
            res.setBody('{"message":"Bad Request","errorCode":"InvalidRequest"}');
            return res;
        }
    }
}
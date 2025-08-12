public class RingCentralAPIService {
    private static final String BASE_URL = 'https://platform.ringcentral.com';
    private static final String TOKEN_ENDPOINT = '/restapi/oauth/token';
    private static final String API_VERSION = '/restapi/v1.0';
    
    @TestVisible
    private static String accessToken;
    
    public class RingCentralException extends Exception {}
    
    public class APIResponse {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String message;
        @AuraEnabled public Map<String, Object> data;
        
        public APIResponse(Boolean success, String message) {
            this.success = success;
            this.message = message;
        }
        
        public APIResponse(Boolean success, String message, Map<String, Object> data) {
            this.success = success;
            this.message = message;
            this.data = data;
        }
    }
    
    public static String getAccessToken() {
        if (String.isBlank(accessToken) || isTokenExpired()) {
            refreshAccessToken();
        }
        return accessToken;
    }
    
    private static void refreshAccessToken() {
        RingCentral_Configuration__c config = RingCentral_Configuration__c.getOrgDefaults();
        
        if (config == null || String.isBlank(config.RC_Client_ID__c) || String.isBlank(config.RC_Client_Secret__c)) {
            throw new RingCentralException('RingCentral configuration not found. Please configure API credentials.');
        }
        
        HttpRequest req = new HttpRequest();
        req.setEndpoint(config.RC_Server_URL__c + TOKEN_ENDPOINT);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        
        String jwtToken = generateJWT(config);
        String body = 'grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=' + jwtToken;
        req.setBody(body);
        
        Http h = new Http();
        HttpResponse res = h.send(req);
        
        if (res.getStatusCode() == 200) {
            Map<String, Object> tokenData = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            accessToken = (String) tokenData.get('access_token');
            Integer expiresIn = (Integer) tokenData.get('expires_in');
            
            Cache.Org.put('RC_AccessToken', accessToken, expiresIn - 60);
        } else {
            throw new RingCentralException('Failed to obtain access token: ' + res.getBody());
        }
    }
    
    public static APIResponse makeAPICall(String endpoint, String method, Map<String, Object> body) {
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(BASE_URL + API_VERSION + endpoint);
            req.setMethod(method);
            req.setHeader('Authorization', 'Bearer ' + getAccessToken());
            req.setHeader('Content-Type', 'application/json');
            req.setTimeout(30000);
            
            if (body != null && (method == 'POST' || method == 'PUT')) {
                req.setBody(JSON.serialize(body));
            }
            
            Http h = new Http();
            HttpResponse res = h.send(req);
            
            Map<String, Object> responseData = null;
            if (String.isNotBlank(res.getBody())) {
                try {
                    responseData = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                } catch (Exception e) {
                    responseData = new Map<String, Object>{'rawResponse' => res.getBody()};
                }
            }
            
            if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
                return new APIResponse(true, 'Success', responseData);
            } else {
                String errorMessage = 'API call failed with status: ' + res.getStatusCode();
                if (responseData != null && responseData.containsKey('message')) {
                    errorMessage = (String) responseData.get('message');
                }
                return new APIResponse(false, errorMessage, responseData);
            }
            
        } catch (Exception e) {
            return new APIResponse(false, 'API call exception: ' + e.getMessage());
        }
    }
    
    public static APIResponse getUserInfo() {
        return makeAPICall('/account/~/extension/~', 'GET', null);
    }
    
    public static APIResponse getCallHistory(Integer page, Integer perPage) {
        String endpoint = '/account/~/call-log';
        if (page != null || perPage != null) {
            List<String> params = new List<String>();
            if (page != null) params.add('page=' + page);
            if (perPage != null) params.add('perPage=' + perPage);
            endpoint += '?' + String.join(params, '&');
        }
        return makeAPICall(endpoint, 'GET', null);
    }
    
    public static APIResponse updatePresence(String presenceStatus) {
        Map<String, Object> presenceData = new Map<String, Object>{
            'userStatus' => presenceStatus
        };
        return makeAPICall('/account/~/extension/~/presence', 'PUT', presenceData);
    }
    
    private static String generateJWT(RingCentral_Configuration__c config) {
        Map<String, Object> header = new Map<String, Object>{
            'alg' => 'HS256',
            'typ' => 'JWT'
        };
        
        Long currentTime = Datetime.now().getTime() / 1000;
        Map<String, Object> payload = new Map<String, Object>{
            'iss' => config.RC_Client_ID__c,
            'sub' => config.RC_Client_ID__c,
            'aud' => config.RC_Server_URL__c + TOKEN_ENDPOINT,
            'iat' => currentTime,
            'exp' => currentTime + 3600
        };
        
        String encodedHeader = EncodingUtil.base64Encode(Blob.valueOf(JSON.serialize(header))).replace('=', '').replace('+', '-').replace('/', '_');
        String encodedPayload = EncodingUtil.base64Encode(Blob.valueOf(JSON.serialize(payload))).replace('=', '').replace('+', '-').replace('/', '_');
        
        String unsigned = encodedHeader + '.' + encodedPayload;
        Blob signature = Crypto.generateMac('HmacSHA256', Blob.valueOf(unsigned), Blob.valueOf(config.RC_Client_Secret__c));
        String encodedSignature = EncodingUtil.base64Encode(signature).replace('=', '').replace('+', '-').replace('/', '_');
        
        return unsigned + '.' + encodedSignature;
    }
    
    private static Boolean isTokenExpired() {
        String cachedToken = (String) Cache.Org.get('RC_AccessToken');
        return String.isBlank(cachedToken);
    }
    
    @TestVisible
    private static void clearToken() {
        accessToken = null;
        Cache.Org.remove('RC_AccessToken');
    }
}
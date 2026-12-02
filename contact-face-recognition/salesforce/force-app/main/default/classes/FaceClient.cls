public with sharing class FaceClient {
    public class TrainPerson {
        public String contactId;
        public String imageBase64;
    }

    public class TrainItem {
        public String contactId;
        public String status;
    }

    public class RecognizeResult {
        public Boolean matched;
        public Id contactId;
        public Decimal distance;
        public Decimal threshold;
        public String reason;
    }

    public static List<TrainItem> train(List<TrainPerson> people) {
        List<Object> payload = new List<Object>();
        for (TrainPerson person : people) {
            payload.add(new Map<String, String>{
                'contactId' => person.contactId,
                'imageBase64' => person.imageBase64
            });
        }
        HttpResponse res = send('/train', JSON.serialize(new Map<String, Object>{
            'people' => payload
        }));
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        List<TrainItem> items = new List<TrainItem>();
        List<Object> results = (List<Object>) body.get('results');
        if (results == null) {
            return items;
        }
        for (Object row : results) {
            Map<String, Object> item = (Map<String, Object>) row;
            TrainItem parsed = new TrainItem();
            parsed.contactId = (String) item.get('contactId');
            parsed.status = (String) item.get('status');
            items.add(parsed);
        }
        return items;
    }

    public static RecognizeResult recognize(String imageBase64) {
        HttpResponse res = send('/recognize', JSON.serialize(new Map<String, String>{
            'imageBase64' => imageBase64
        }));
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        RecognizeResult out = new RecognizeResult();
        out.matched = body.get('matched') == true;
        out.reason = (String) body.get('reason');
        if (body.get('distance') != null) {
            out.distance = Decimal.valueOf(String.valueOf(body.get('distance')));
        }
        if (body.get('threshold') != null) {
            out.threshold = Decimal.valueOf(String.valueOf(body.get('threshold')));
        }
        if (out.matched && body.get('contactId') != null) {
            out.contactId = (Id) String.valueOf(body.get('contactId'));
        }
        return out;
    }

    private static HttpResponse send(String path, String jsonBody) {
        Face_Service_Setting__mdt setting = Face_Service_Setting__mdt.getInstance('Default');
        if (setting == null || String.isBlank(setting.Endpoint__c)) {
            throw auraError('Face Service Setting "Default" has no endpoint.');
        }
        HttpRequest req = new HttpRequest();
        String endpoint = setting.Endpoint__c.trim();
        if (endpoint.endsWith('/')) {
            endpoint = endpoint.removeEnd('/');
        }
        req.setEndpoint(endpoint + path);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('X-API-Key', setting.Api_Key__c);
        req.setTimeout(120000);
        req.setBody(jsonBody);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw auraError('Face service returned HTTP ' + res.getStatusCode() + '.');
        }
        return res;
    }

    private static AuraHandledException auraError(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}

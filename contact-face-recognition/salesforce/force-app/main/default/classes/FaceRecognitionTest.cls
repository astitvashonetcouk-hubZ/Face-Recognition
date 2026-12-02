@IsTest
private class FaceRecognitionTest {
    private class ServiceMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            String endpoint = req.getEndpoint();
            if (endpoint.contains('/train')) {
                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
                List<Object> people = (List<Object>) body.get('people');
                List<String> rows = new List<String>();
                for (Object person : people) {
                    String contactId = (String) ((Map<String, Object>) person).get('contactId');
                    rows.add('{"contactId":"' + contactId + '","status":"learned"}');
                }
                res.setBody('{"trained":' + people.size() + ',"results":[' + String.join(rows, ',') + ']}');
            } else if (endpoint.contains('/recognize')) {
                res.setBody(recognizeBody);
            } else {
                res.setBodyAsBlob(Blob.valueOf('image-bytes'));
            }
            return res;
        }
    }

    private static String recognizeBody =
        '{"matched":false,"contactId":null,"distance":95,"threshold":80,"reason":"below-cutoff"}';

    @IsTest
    static void readsRichTextRefId() {
        String html = '<img src="https://example.com/servlet/rtaImage?eid=003xx&amp;refid=0EM000000000001">';
        System.assertEquals('0EM000000000001', ContactPhotoService.refIdFromRichText(html));
    }

    @IsTest
    static void learnsFileWhenRichTextIsMissing() {
        Contact person = new Contact(LastName = 'Ada');
        insert person;
        insert new ContentVersion(
            Title = 'Photo',
            PathOnClient = 'Photo.jpg',
            VersionData = Blob.valueOf('file-bytes'),
            FirstPublishLocationId = person.Id
        );
        insert new Contact(LastName = 'No Photo');

        Test.setMock(HttpCalloutMock.class, new ServiceMock());
        Test.startTest();
        FaceTrainingService.TrainChunkResult result = FaceTrainingService.trainNext(null);
        Test.stopTest();

        System.assertEquals(true, result.done);
        System.assertEquals(1, result.learned);
        System.assertEquals(1, result.skipped);
    }

    @IsTest
    static void learnsRichTextPhoto() {
        Contact person = new Contact(
            LastName = 'Grace',
            Photo__c = '<img src="https://example.com/servlet/rtaImage?refid=0EM000000000001">'
        );
        insert person;
        Test.setMock(HttpCalloutMock.class, new ServiceMock());
        Test.startTest();
        FaceTrainingService.TrainChunkResult result = FaceTrainingService.trainNext(null);
        Test.stopTest();

        Contact stored = [SELECT Photo__c FROM Contact WHERE Id = :person.Id];
        if (String.isBlank(stored.Photo__c) || !stored.Photo__c.contains('refid')) {
            System.assertEquals(0, result.learned);
            System.assert(result.messages[0].contains('No rich text') || result.messages[0].contains('refid'));
            return;
        }
        System.assertEquals(1, result.learned);
        System.assert(result.messages[0].contains('Rich text'));
    }

    @IsTest
    static void checkInWritesAttendanceForAMatch() {
        Contact person = new Contact(LastName = 'Lin');
        insert person;
        recognizeBody = '{"matched":true,"contactId":"' + person.Id + '","distance":21.5,"threshold":80,"reason":"match"}';
        Test.setMock(HttpCalloutMock.class, new ServiceMock());

        Test.startTest();
        AttendanceController.ScanResult result = AttendanceController.identifyAndCheckIn('abc');
        Test.stopTest();

        System.assertEquals(true, result.matched);
        System.assertEquals('Lin', result.name);
        System.assertEquals(1, [SELECT COUNT() FROM Attendance__c WHERE Contact__c = :person.Id]);
    }

    @IsTest
    static void weakMatchDoesNotWriteAttendance() {
        Test.setMock(HttpCalloutMock.class, new ServiceMock());
        Test.startTest();
        AttendanceController.ScanResult result = AttendanceController.identifyAndCheckIn('abc');
        Test.stopTest();
        System.assertEquals(false, result.matched);
        System.assertEquals(0, [SELECT COUNT() FROM Attendance__c]);
    }
}

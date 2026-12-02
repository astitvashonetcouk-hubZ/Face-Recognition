public with sharing class AttendanceController {
    public class ScanResult {
        @AuraEnabled public Boolean matched;
        @AuraEnabled public String name;
        @AuraEnabled public Id contactId;
        @AuraEnabled public Decimal distance;
        @AuraEnabled public Decimal threshold;
        @AuraEnabled public String reason;
        @AuraEnabled public Id attendanceId;
    }

    @AuraEnabled
    public static ScanResult identifyAndCheckIn(String photoBase64) {
        if (String.isBlank(photoBase64)) {
            throw auraError('Photo is required.');
        }
        FaceClient.RecognizeResult recognized = FaceClient.recognize(photoBase64);
        ScanResult out = new ScanResult();
        out.matched = recognized.matched;
        out.distance = recognized.distance;
        out.threshold = recognized.threshold;
        out.reason = recognized.reason;
        if (recognized.matched != true || recognized.contactId == null) {
            out.matched = false;
            return out;
        }

        List<Contact> people = [
            SELECT Name
            FROM Contact
            WHERE Id = :recognized.contactId
            LIMIT 1
        ];
        if (people.isEmpty()) {
            out.matched = false;
            out.reason = 'unknown-contact';
            return out;
        }

        out.contactId = people[0].Id;
        out.name = people[0].Name;
        Attendance__c attendance = new Attendance__c(
            Contact__c = out.contactId,
            Staff__c = UserInfo.getUserId(),
            Check_In_Time__c = System.now(),
            Recognized_Name__c = out.name,
            Match_Distance__c = out.distance
        );
        insert attendance;
        out.attendanceId = attendance.Id;
        return out;
    }

    private static AuraHandledException auraError(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}

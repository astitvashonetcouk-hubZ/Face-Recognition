public with sharing class ContactPhotoService {
    public class PhotoResult {
        public Id contactId;
        public String name;
        public String imageBase64;
        public String source;
        public String skipReason;
    }

    public static List<PhotoResult> loadChunk(Id afterContactId, Integer chunkSize) {
        Integer size = chunkSize == null ? 5 : chunkSize;
        List<Contact> contacts;
        if (afterContactId == null) {
            contacts = [
                SELECT Id, Name, Photo__c
                FROM Contact
                ORDER BY Id
                LIMIT :size
            ];
        } else {
            contacts = [
                SELECT Id, Name, Photo__c
                FROM Contact
                WHERE Id > :afterContactId
                ORDER BY Id
                LIMIT :size
            ];
        }

        Map<Id, Id> fileVersionByContact = latestPhotoFile(contacts);
        Map<Id, Blob> fileBytes = fileBytes(fileVersionByContact.values());
        List<PhotoResult> results = new List<PhotoResult>();

        for (Contact person : contacts) {
            PhotoResult row = new PhotoResult();
            row.contactId = person.Id;
            row.name = person.Name;

            if (String.isNotBlank(person.Photo__c)) {
                String refId = refIdFromRichText(person.Photo__c);
                if (refId == null) {
                    row.skipReason = 'Rich text photo has no refid.';
                } else {
                    Blob image = downloadRichText(person.Id, refId);
                    if (image != null && image.size() > 0) {
                        row.imageBase64 = EncodingUtil.base64Encode(image);
                        row.source = 'Rich text';
                        results.add(row);
                        continue;
                    }
                    row.skipReason = 'Rich text photo could not be downloaded.';
                }
            }

            Blob file = fileBytes.get(fileVersionByContact.get(person.Id));
            if (file != null && file.size() > 0) {
                row.imageBase64 = EncodingUtil.base64Encode(file);
                row.source = 'File titled Photo';
                row.skipReason = null;
            } else if (row.skipReason == null) {
                row.skipReason = 'No rich text photo and no File titled Photo.';
            }
            results.add(row);
        }
        return results;
    }

    private static Map<Id, Id> latestPhotoFile(List<Contact> contacts) {
        Map<Id, Id> versionByContact = new Map<Id, Id>();
        if (contacts.isEmpty()) {
            return versionByContact;
        }
        Set<Id> contactIds = new Map<Id, Contact>(contacts).keySet();
        for (ContentDocumentLink link : [
            SELECT LinkedEntityId, ContentDocument.Title, ContentDocument.LatestPublishedVersionId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :contactIds
        ]) {
            if (link.ContentDocument.Title == 'Photo') {
                versionByContact.put(link.LinkedEntityId, link.ContentDocument.LatestPublishedVersionId);
            }
        }
        return versionByContact;
    }

    private static Map<Id, Blob> fileBytes(Iterable<Id> versionIds) {
        Set<Id> ids = new Set<Id>();
        for (Id versionId : versionIds) {
            if (versionId != null) {
                ids.add(versionId);
            }
        }
        Map<Id, Blob> bytes = new Map<Id, Blob>();
        if (ids.isEmpty()) {
            return bytes;
        }
        for (ContentVersion version : [
            SELECT Id, VersionData
            FROM ContentVersion
            WHERE Id IN :ids
        ]) {
            bytes.put(version.Id, version.VersionData);
        }
        return bytes;
    }

    @TestVisible
    private static String refIdFromRichText(String html) {
        if (String.isBlank(html)) {
            return null;
        }
        Matcher matcher = Pattern.compile('(?i)refid=([a-zA-Z0-9]+)').matcher(html.unescapeHtml4());
        return matcher.find() ? matcher.group(1) : null;
    }

    private static Blob downloadRichText(Id contactId, String refId) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(
            URL.getOrgDomainUrl().toExternalForm()
            + '/services/data/v62.0/sobjects/Contact/'
            + contactId
            + '/richTextImageFields/Photo__c/'
            + refId
        );
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + UserInfo.getSessionId());
        req.setTimeout(60000);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            return null;
        }
        return res.getBodyAsBlob();
    }
}

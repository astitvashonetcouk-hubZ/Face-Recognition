public with sharing class FaceTrainingService {
    public class TrainChunkResult {
        @AuraEnabled public Id lastContactId;
        @AuraEnabled public Boolean done;
        @AuraEnabled public Integer learned;
        @AuraEnabled public Integer skipped;
        @AuraEnabled public List<String> messages;
    }

    @AuraEnabled
    public static TrainChunkResult trainNext(Id afterContactId) {
        List<ContactPhotoService.PhotoResult> photos = ContactPhotoService.loadChunk(afterContactId, 5);
        TrainChunkResult out = new TrainChunkResult();
        out.messages = new List<String>();
        out.learned = 0;
        out.skipped = 0;
        if (photos.isEmpty()) {
            out.done = true;
            return out;
        }

        out.lastContactId = photos[photos.size() - 1].contactId;
        out.done = photos.size() < 5;

        List<FaceClient.TrainPerson> people = new List<FaceClient.TrainPerson>();
        Map<Id, ContactPhotoService.PhotoResult> byId = new Map<Id, ContactPhotoService.PhotoResult>();
        for (ContactPhotoService.PhotoResult photo : photos) {
            byId.put(photo.contactId, photo);
            if (String.isBlank(photo.imageBase64)) {
                out.skipped++;
                out.messages.add(photo.name + ': ' + photo.skipReason);
                continue;
            }
            FaceClient.TrainPerson person = new FaceClient.TrainPerson();
            person.contactId = photo.contactId;
            person.imageBase64 = photo.imageBase64;
            people.add(person);
        }

        if (!people.isEmpty()) {
            for (FaceClient.TrainItem item : FaceClient.train(people)) {
                ContactPhotoService.PhotoResult photo = byId.get((Id) item.contactId);
                String name = photo == null ? item.contactId : photo.name;
                String source = photo == null ? '' : ' (' + photo.source + ')';
                if (item.status == 'learned') {
                    out.learned++;
                    out.messages.add(name + source + ': learned.');
                } else {
                    out.skipped++;
                    out.messages.add(name + source + ': ' + item.status + '.');
                }
            }
        }
        return out;
    }
}

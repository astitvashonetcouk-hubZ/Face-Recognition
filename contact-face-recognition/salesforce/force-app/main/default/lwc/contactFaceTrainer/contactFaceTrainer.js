import { LightningElement } from 'lwc';
import trainNext from '@salesforce/apex/FaceTrainingService.trainNext';

export default class ContactFaceTrainer extends LightningElement {
    running = false;
    lines = [];
    errorMessage;

    async learn() {
        this.running = true;
        this.errorMessage = undefined;
        this.lines = [];
        let afterContactId = null;
        let done = false;
        let sequence = 0;
        try {
            while (!done) {
                const result = await trainNext({ afterContactId });
                const messages = result.messages || [];
                this.lines = this.lines.concat(messages.map((text) => ({
                    key: `${sequence++}`,
                    text
                })));
                done = result.done;
                afterContactId = result.lastContactId;
            }
            if (this.lines.length === 0) {
                this.lines = [{ key: 'empty', text: 'No Contacts were found.' }];
            }
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Learning failed.';
        } finally {
            this.running = false;
        }
    }
}

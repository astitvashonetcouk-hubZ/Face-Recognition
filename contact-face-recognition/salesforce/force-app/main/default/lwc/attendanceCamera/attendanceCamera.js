import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import identifyAndCheckIn from '@salesforce/apex/AttendanceController.identifyAndCheckIn';

const STATE = { IDLE: 'idle', LIVE: 'live', MATCHED: 'matched' };

export default class AttendanceCamera extends LightningElement {
    state = STATE.IDLE;
    stream;
    scanTimer;
    isSaving = false;
    errorMessage;
    statusMessage;
    recognizedName;
    distance;
    attendanceId;

    get isIdle() { return this.state === STATE.IDLE; }
    get isLive() { return this.state === STATE.LIVE; }
    get isMatched() { return this.state === STATE.MATCHED; }
    get videoWrapperClass() { return this.isLive ? '' : 'slds-hide'; }

    async startCamera() {
        this.errorMessage = undefined;
        this.statusMessage = 'Starting camera...';
        this.recognizedName = undefined;
        this.attendanceId = undefined;

        if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
            this.errorMessage = 'Camera API not available. Open this page in Chrome or Safari over HTTPS.';
            return;
        }
        try {
            this.stream = await navigator.mediaDevices.getUserMedia({
                video: { facingMode: 'user', width: { ideal: 1280 }, height: { ideal: 720 } },
                audio: false
            });
            const video = this.refs.video;
            video.srcObject = this.stream;
            await video.play();
            this.state = STATE.LIVE;
            this.statusMessage = 'Looking for a face...';
            this.scanTimer = window.setInterval(() => this.scanFrame(), 2000);
        } catch (err) {
            this.errorMessage = this.friendlyError(err);
            this.statusMessage = undefined;
        }
    }

    scanFrame() {
        if (this.isSaving || this.state !== STATE.LIVE) {
            return;
        }
        const video = this.refs.video;
        const canvas = this.refs.canvas;
        if (!video || !video.videoWidth) {
            return;
        }
        canvas.width = video.videoWidth;
        canvas.height = video.videoHeight;
        canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
        const base64 = canvas.toDataURL('image/jpeg', 0.7).split(',')[1];
        this.identify(base64);
    }

    async identify(photoBase64) {
        this.isSaving = true;
        try {
            const result = await identifyAndCheckIn({ photoBase64 });
            if (result && result.matched) {
                this.recognizedName = result.name;
                this.distance = result.distance;
                this.attendanceId = result.attendanceId;
                this.statusMessage = undefined;
                this.state = STATE.MATCHED;
                this.stopCamera();
                this.dispatchEvent(new ShowToastEvent({
                    title: result.name,
                    message: 'Attendance recorded.',
                    variant: 'success'
                }));
                return;
            }
            this.statusMessage = this.explain(result);
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Could not scan the face.';
            this.stopCamera();
            this.state = STATE.IDLE;
        } finally {
            this.isSaving = false;
        }
    }

    explain(result) {
        if (!result) {
            return 'Still looking...';
        }
        if (result.reason === 'no-face') {
            return 'No face in the frame yet. Step in front of the camera.';
        }
        if (result.reason === 'no-model') {
            return 'No Contact faces have been learned yet. Run Learn contact photos first.';
        }
        if (result.reason === 'below-cutoff') {
            return `No confident match. Distance ${result.distance}, cutoff ${result.threshold}. A smaller distance is a closer face.`;
        }
        return 'Still looking...';
    }

    stop() {
        this.stopCamera();
        this.state = STATE.IDLE;
        this.statusMessage = undefined;
    }

    stopCamera() {
        if (this.scanTimer) {
            window.clearInterval(this.scanTimer);
            this.scanTimer = undefined;
        }
        if (this.stream) {
            this.stream.getTracks().forEach((track) => track.stop());
            this.stream = undefined;
        }
        if (this.refs.video) {
            this.refs.video.srcObject = null;
        }
    }

    disconnectedCallback() {
        this.stopCamera();
    }

    friendlyError(err) {
        switch (err && err.name) {
            case 'NotAllowedError':
                return 'Camera permission denied. Allow camera access in the browser site settings and try again.';
            case 'NotFoundError':
                return 'No camera found on this device.';
            case 'NotReadableError':
                return 'Camera is in use by another app. Close it and try again.';
            case 'OverconstrainedError':
                return 'The requested camera settings are not supported by this device.';
            default:
                return 'Unable to start camera: ' + (err && err.message ? err.message : err);
        }
    }
}

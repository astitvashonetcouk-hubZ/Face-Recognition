# Contact face recognition

This project names a person standing at a camera by comparing their face with photos already stored on Salesforce Contacts.

Salesforce stores the Contacts and shows the name. A small Python service does the face comparison. The browser never talks to Python. It talks only to Apex, and Apex calls Python.

The public Salesforce Site is not part of this build.

## The words people will ask you to define

| Word | Meaning in this project |
|---|---|
| Contact | The Salesforce person. The photo stays on this record. |
| Rich text Photo | The field `Photo__c`. This is the first place the learn job looks. |
| File titled Photo | A Salesforce File linked to the Contact whose title is exactly `Photo`. Used when the rich text picture cannot be read. |
| Learn / train | Read the saved Contact photos once and teach the Python service those faces. |
| Recognize / scan | Compare one live camera frame with the faces that were taught. |
| OpenCV | The free library that finds a face in a picture. Source: https://opencv.org |
| LBPH | The method inside OpenCV that turns a gray face into a texture pattern and measures how close two patterns are. |
| Distance | The closeness score. **Smaller means a closer face.** |
| Cutoff | The largest distance you still accept. The service starts at 80. A result of 81 is rejected. |
| Flask | The Python web server that exposes two URLs, `/train` and `/recognize`. |
| Apex | Salesforce code. It is the only thing allowed to call Flask. |
| LWC | The Lightning page: one button learns photos, the other runs the camera. |

There is no third-party face API to sign up for. The API is the Flask app in `face-service`.

## How the system is split

```
Job 1, done by an admin, only when photos change
  Contact photo  ->  Apex  ->  POST /train  ->  model file on the Python server

Job 2, done by the camera, every couple of seconds
  Camera frame   ->  Apex  ->  POST /recognize  ->  Contact name  ->  Attendance row
```

A camera click does not open every Contact. Job 1 already did that. Job 2 only compares the live frame with the model.

## Step 1. Run the face service on your machine

Python 3.12 is installed, and `face-service\.venv` already has Flask and OpenCV. Open a new terminal (so it can see Python), then:

```powershell
cd $HOME\contact-face-recognition\face-service
.\.venv\Scripts\Activate.ps1
python app.py
```

If you are setting this up on another computer, install Python 3.11 or newer and run `py -3 -m venv .venv`, then `pip install -r requirements.txt`, before `python app.py`.

Leave that window open. It listens on `http://127.0.0.1:5000`.

Check it:

```powershell
curl http://127.0.0.1:5000/health
```

You should see `"ok": true` and `"learnedContacts": 0`.

What `app.py` does when a picture arrives:

1. Decodes the base64 JPEG.
2. Uses a Haar cascade to find the largest face rectangle.
3. Converts that crop to gray, resizes it to 200 by 200 pixels, and evens out the brightness.
4. On `/train`, saves that crop as `data/gallery/<ContactId>.jpg` and rebuilds `data/model.yml`.
5. On `/recognize`, compares the new crop with the model.

LBPH can only store a number for each person, not a Salesforce Id. `data/labels.json` is the translation table: `"0"` means one Contact Id, `"1"` means another. Rebuilding the model rewrites that table from the gallery folder.

The request header `X-API-Key` must be `dev-key` unless you set the `FACE_API_KEY` environment variable. `/health` is the only URL that does not ask for the key.

Run the local tests from `face-service` after the install:

```powershell
python -m unittest test_app.py
```

These tests use blank pictures. A blank picture has no face, so they do not prove a real person can be recognized. That comes in step 2.

## Step 2. Teach it one face without Salesforce

1. Open a Contact in Salesforce and copy its 18-character Id.
2. Save a clear front-facing photo as:

   `face-service/sample-photos/<that Contact Id>.jpg`

3. In a second terminal, with the service still running:

```powershell
cd face-service
.\.venv\Scripts\Activate.ps1
python train_folder.py
```

A learned person comes back as `"status": "learned"`. `"no-face"` means OpenCV could not find a face in that file. Use a larger, front-facing photo.

4. Take another photo of the same person and run:

```powershell
python recognize_file.py path\to\the\new\photo.jpg
```

Read the JSON:

| Field | What to say about it |
|---|---|
| `matched: true` | The distance was at or under the cutoff. `contactId` is the person. |
| `matched: false` and `reason: "below-cutoff"` | A face was found, and it was not close enough. No Contact Id is returned. |
| `reason: "no-face"` | Nobody was detected in the frame. |
| `reason: "no-model"` | Job 1 has not learned anyone yet. |
| `distance` | Smaller is closer. Compare it with `threshold`. |

If the right person comes back with a distance around 60, the cutoff of 80 is fine. If the right person comes back at 90, raise the cutoff by starting the service with:

```powershell
$env:MAX_DISTANCE = "100"
python app.py
```

A higher cutoff accepts more faces, including the wrong person. A lower cutoff rejects more true matches. You choose the number from photos of your own Contacts. There is no universal safe number.

One stored headshot is a thin lesson for LBPH. The service makes a few brighter, darker, and mirrored copies so the model has more than a single sample. A live camera angle that differs a lot from the stored photo can still miss.

## Step 3. The Salesforce data that must already exist

For every person the camera should name:

1. A Contact record.
2. A face photo in one of these places:
   - the rich text field **Photo** (`Photo__c`), or
   - a File on that Contact whose title is exactly `Photo`.

The learn job tries the rich text field first. Salesforce stores that image inside the HTML, in an `<img>` tag that carries a `refid`. Apex downloads the bytes with Salesforce's own REST call:

`GET /services/data/v62.0/sobjects/Contact/{id}/richTextImageFields/Photo__c/{refid}`

When the field is empty, the `refid` is missing, or that download fails, Apex reads the latest File titled `Photo` from `ContentVersion.VersionData`. That read stays inside Salesforce and does not need an extra web call.

A Contact with neither photo is skipped and named in the learn log.

## Step 4. Put the Salesforce code in the org

The metadata is in `salesforce/`. It adds:

| Piece | Why it exists |
|---|---|
| `Contact.Photo__c` | Rich text photo field. |
| `Attendance__c` | The row written when a face matches. Lookup to Contact, check-in time, recognized name, distance. |
| `Face_Service_Setting__mdt` record `Default` | The Python URL and the API key Apex sends. |
| Remote Site `Face_Service` | Salesforce refuses a callout until the host is listed. |
| `FaceClient` | Posts JSON to `/train` and `/recognize`. |
| `ContactPhotoService` | Rich text first, File titled Photo second. |
| `FaceTrainingService` | Walks Contacts five at a time. |
| `AttendanceController` | One camera frame in. Name and attendance row out. |
| `contactFaceTrainer` | The **Learn contact photos** button. |
| `attendanceCamera` | Starts the camera, then scans on its own. |

Deploy with the Salesforce CLI from the `salesforce` folder:

```powershell
sf project deploy start --source-dir force-app
```

If this org already has an `Attendance__c` object, do not deploy that object. Deploy the classes, the Lightning components, the Contact field, the custom metadata, and the remote site. Then add any missing fields the controller writes: `Contact__c`, `Check_In_Time__c`, `Recognized_Name__c`, `Match_Distance__c`. `Staff__c` stores the logged-in user who ran the camera, not the person who was recognized.

Add both components to a Lightning App page:

- **Learn contact photos**
- **Contact check-in camera**

## Step 5. Give Salesforce a URL it can actually reach

Salesforce runs in the cloud. It cannot call `http://127.0.0.1:5000` on your laptop.

Put the Python app on a public HTTPS address. Two practical choices:

- Deploy `face-service` to a host such as Render, the same kind of host used in the LinkedIn demo.
- Or, for a private test, open a tunnel from your running laptop service to a public HTTPS URL.

Then change both of these to that exact origin, including `https://`:

- Setup → Custom Metadata Types → Face Service Setting → **Default** → Endpoint. API Key stays `dev-key` unless you changed `FACE_API_KEY`.
- Setup → Remote Site Settings → **Face_Service** → the same origin.

The rich text download is a second callout, back into your own org. Add a Remote Site for your My Domain as well, for example `https://yourdomain.my.salesforce.com`. The File titled Photo path does not need that site. Use the File path first if the rich text call fails with a session or remote-site error. Lightning sometimes withholds `UserInfo.getSessionId()`, and then the rich text download cannot authorize. The File fallback still works.

## Step 6. Learn the Contacts

Open the page and click **Learn contact photos**.

The button calls `FaceTrainingService.trainNext`. Each call:

1. Reads the next five Contacts.
2. For each one, loads the rich text image or the File titled `Photo`.
3. Sends that batch to `POST /train`.
4. Shows one line per Contact: learned, no face, or skipped.

Click it again after you add or replace a photo. The gallery file for that Contact Id is overwritten and the whole model is rebuilt. The camera can only name people who were in the last successful learn.

Five Contacts per call keeps the photo payload under Apex heap and callout limits. The button repeats until the last page is shorter than five, then one extra call confirms there is nobody left.

## Step 7. Scan a face

Click **Start Camera** and allow the browser prompt. That click is required. A browser will not turn a camera on by itself.

After that there is no Take Photo button and no Submit button. Every two seconds the component:

1. Copies the current video frame onto a hidden canvas.
2. Turns it into a JPEG.
3. Calls `AttendanceController.identifyAndCheckIn`.

Apex posts the JPEG to `/recognize`. Three answers are possible:

| Service answer | What the page does |
|---|---|
| No face, or distance above the cutoff | Leaves the camera on and explains the distance. Writes nothing. |
| Distance at or under the cutoff, and the Contact exists | Shows the name, inserts one `Attendance__c`, stops the camera. |
| Service error | Shows the message and stops. |

**Scan the next person** starts the camera again.

The live preview is mirrored so it feels like a mirror. The JPEG sent to Apex is not mirrored. The recognizer needs the same orientation as the stored photo.

The camera image is not saved as a File. The attendance row stores the name, the Contact, the time, and the distance. Keeping every scan would store a biometric image on each attempt.

## What to say when someone asks if it is secure

- The Python URL requires the `X-API-Key` header. Apex sends it. The page does not know the key.
- A weak match returns no Contact Id. The closest rejected person is not sent to the browser.
- The page shows the name, not the email or phone.
- LBPH compares a picture. It does not know whether a live person is in front of the lens. A printed copy of the Contact photo can score as that person. OpenCV's own documentation describes LBPH as a recognizer with a distance threshold, not as a check against fake faces: https://docs.opencv.org/4.x/df/d25/classcv_1_1face_1_1LBPHFaceRecognizer.html
- A 2024 study of OpenCV's recognizers found LBPH usable for a small set of people in controlled light, and weak when the face is turned or very small: https://dl.acm.org/doi/fullHtml/10.1145/3641032.3641056
- There is no published security review of the LinkedIn Salesforce demo. This repo is the implementation of that shape, and it has not been penetration-tested either.
- Face photos are biometric data. Learning copies them to the Python server. Treat that server like a system that holds employee photos: HTTPS, a real API key, and no image bodies in the logs.

This is fit for suggesting a Contact name inside your org. It is not fit for unlocking a door or granting access.

## What is left out on purpose

- The guest Site page, where someone scans without logging in.
- `insert as user`. The original attendance class used it. This version uses a normal insert so an admin can run the first test. Put user-mode DML back when a less-privileged profile runs the page, and grant that profile access only to `Contact.Name` and the attendance fields.
- Sign-out and working hours. A match writes one check-in row.

## If something fails

| What you see | What it usually means |
|---|---|
| `No Contact faces have been learned yet` | The learn button has not had a successful `learned` line, or the Python process was restarted on a host with no saved `data/` folder. |
| `No face in the frame yet` | The person is too far, sideways, or in the dark. Haar needs a front-facing face. |
| `No confident match` plus a distance | The face was found. Compare the number with the cutoff and retake the stored photo in similar light. |
| `Face service returned HTTP 401` | The API key in custom metadata does not match `FACE_API_KEY`. |
| Callout error, or HTTP 0 | The Remote Site does not match the endpoint, or the Python host is asleep or down. A free Render app can take half a minute to wake. The Apex timeout is 120 seconds for that reason. |
| Rich text lines say the photo could not be downloaded, File lines succeed | Add the My Domain remote site, or keep using Files titled `Photo`. |
| `Unauthorized endpoint` | Salesforce blocked the host. Update Remote Site Settings. |

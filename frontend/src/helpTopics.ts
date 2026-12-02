/* The text behind every "?" help icon: what each function does and how to operate it, step by step.
   Each entry points to the section of the user manual (or another guide) that covers it in full.
   Filters, analyses and measurements are explained from their own descriptions and parameter help,
   which come from the server, so a new filter gets a help card without an entry here. */

import type { HelpDocId } from "./help";
import type { AnalysisSchema, FilterSchema, MeasureMethod, ParamSchema } from "./types";

export interface HelpContent {
  title: string;
  /** What the function does, in one or two sentences. */
  what?: string;
  /** How to operate it, in order. */
  steps?: string[];
  /** Things worth knowing: limits, cautions, shortcuts. */
  tips?: string[];
  /** Settings and what each one does. */
  params?: [string, string][];
  /** The published method it follows. */
  reference?: string;
  /** Guide and heading id (or the start of one) to open for more. */
  guide?: [HelpDocId, string];
  guideLabel?: string;
}

const manual = (anchor: string): [HelpDocId, string] => ["user-manual", anchor];

export const HELP_TOPICS = {
  // Case list and top bar ------------------------------------------------------------------------
  cases: {
    title: "Cases",
    what: "A case holds the evidence, enhancement chains, analyses, measurements and audit log of one investigation.",
    steps: [
      "Type a case name or reference in the box and click Create case. The new case opens.",
      "To open an existing case, click its row in the list.",
      "To come back to this list from inside a case, click the Lucida logo at the top left, or File > Cases.",
    ],
    tips: ["Cases cannot be renamed or deleted: the case and its audit log are kept as the record of the work."],
    guide: manual("4-cases"),
  },
  jobs: {
    title: "Jobs",
    what: "The shared queue of heavy work (renders, analyses, conversions, reports) for every examiner on this machine.",
    steps: [
      "Click Jobs to open the list. The counts on the button are jobs running and jobs waiting.",
      "Each row shows the job, what it works on, who started it and its place in line (#1 runs next).",
      "Tick Mine to see only your own jobs.",
      "Click ✕ on a waiting job to take it out of the queue. A job that has started runs to the end.",
    ],
    tips: ["When a place frees up, the examiner with the fewest jobs running goes next, so one person's twenty analyses do not block a colleague's single render."],
    guide: manual("172-the-job-queue"),
  },
  examiner: {
    title: "Examiner name",
    what: "The name every action is recorded under in the audit log and the report.",
    steps: ["Click the name at the top right.", "Type the name of the person now using Lucida and click Save."],
    tips: ["Change it whenever someone else takes over the workstation, so the log says who did what."],
    guide: manual("171-the-examiner-name"),
  },
  users: {
    title: "Users",
    what: "The people who can sign in to this server, and their roles. Only an administrator sees this.",
    steps: [
      "Fill in user name, full name and a password of at least 12 characters, choose a role and click Add user.",
      "admin: everything, every case, user management. examiner: works on cases they are a member of. reviewer: reads member cases and records review decisions, notes and bookmarks. viewer: reads member cases only.",
      "Use disable to stop someone signing in without deleting their record, and reset to give them a new password (this also signs them out).",
    ],
    tips: ["Five wrong passwords lock an account for 15 minutes."],
    guide: ["deployment", "sign-in-for-a-shared-server"],
    guideLabel: "Read more in Installation and settings",
  },

  // Evidence panel ---------------------------------------------------------------------------------
  evidence: {
    title: "Evidence",
    what: "The images, videos and recorder exports in this case. Each file is hashed (SHA-256 and MD5) and stored read-only as it is added.",
    steps: [
      "Click + Add (or press Ctrl+O) and choose one or more files, or drag files onto this panel.",
      "Click an item to select it. The viewer, the frame strip and the tools tabs then work on it.",
      "Hover an item to see its size, who added it and when, and its full hashes.",
      "Click Triage to run the Smart Report on every item; a coloured light then shows where to look first.",
      "Click 🗑 on a row to remove an item added by mistake. Type a reason if you like, then Remove.",
    ],
    tips: [
      "IMG is a still image, VID a video, REC a recorder export that must be converted first.",
      "Removing only hides an item; the original stays stored and the removal is logged. Show removed (n) at the bottom brings it back.",
    ],
    guide: manual("5-evidence"),
  },
  triage: {
    title: "Triage",
    what: "Runs the Smart Report on every item in the case and colours the light next to each one: red, yellow or green.",
    steps: [
      "Click Triage at the top of the evidence panel.",
      "Wait for the lights to appear next to the items. Hover a light for its one-line reason.",
      "Open the Authenticate tab on a red or yellow item to see each reason in full.",
    ],
    tips: ["A colour says where to look first. Green is not a finding that the item is authentic.", "A summary is written as a case note, labelled agent opinion."],
    guide: manual("91-smart-report-and-triage"),
  },
  evidenceActions: {
    title: "Verify and download the original",
    what: "Checks that the stored original of the selected item is unchanged, or saves an exact copy of it.",
    steps: [
      "Select an item in the evidence list.",
      "Click ✓ Verify to re-hash the stored original and check it is still read-only. The result is shown and logged.",
      "Click ⤓ Original to save an exact copy of the original file.",
    ],
    guide: manual("52-verifying-and-downloading-originals"),
  },
  removedEvidence: {
    title: "Removed evidence",
    what: "Items removed from the case. Nothing was deleted: they are only hidden, and each removal is in the audit log.",
    steps: [
      "Click Show removed (n) to list them. Hover one to see who removed it, when and why.",
      "Click Restore to bring an item back. The restore is logged.",
    ],
    guide: manual("54-removing-evidence"),
  },
  recorderExport: {
    title: "Recorder export",
    what: "Turns a vendor DVR/NVR file that ordinary players cannot open into a working copy you can view and process. The original is not changed.",
    steps: [
      "Read the identification line (for example \"Identified as Dahua DAV · carries H264 video\").",
      "Choose a method. parse reads the vendor file itself and keeps every frame byte-identical with the recorder's own timing; remux copies the stream into a standard file with FFmpeg; carve pulls the raw video out of an unknown container.",
      "For carve, type the recorder's frame rate, because the raw stream has no timestamps.",
      "Click Make working copy. It appears as a new, linked item in the evidence list. Work on that copy.",
    ],
    tips: ["Prefer parse when it is offered: it keeps the recorder's clock, and lists gaps and timestamps that go backwards."],
    guide: manual("53-recorder-dvr-exports"),
  },
  recorderTiming: {
    title: "Recorder timing",
    what: "What the recorder's own timing says about a working copy made by parse: frames, frame rates, the recorder clock span, gaps and anomalies.",
    steps: [
      "Select a working copy made with parse; this panel appears under the evidence list.",
      "Compare the measured frame rate with the rate the recorder wrote, and read any gaps or backward timestamps listed.",
      "The frame strip then shows each frame's recorder time.",
    ],
    guide: manual("53-recorder-dvr-exports"),
  },

  // Viewer -------------------------------------------------------------------------------------------
  viewer: {
    title: "Viewer",
    what: "Shows the selected item, the result of a chain at the selected step, or an analysis map.",
    steps: [
      "Scroll the mouse wheel to zoom (it follows the cursor); drag to pan.",
      "Click Fit (or press F) to see the whole image; click 1:1 (or press 1) for one image pixel per screen pixel.",
      "Read the pixel under the cursor (x, y and R, G, B) in the bar under the image.",
      "Hold B at any time to peek at the original.",
    ],
    tips: ["Above 100 % pixels are drawn as sharp squares, so you see the real pixels. From 1600 % a pixel grid is drawn."],
    guide: manual("61-the-viewer"),
  },
  compare: {
    title: "Compare with the original",
    what: "Puts the original next to the result, so you can see exactly what the chain changed.",
    steps: [
      "Swipe: the original on the left, the result on the right; drag the yellow divider.",
      "Side by side: two panes that zoom and pan together.",
      "Flip: one image at a time; press T or click the label at the bottom to switch.",
      "Opacity: the original laid over the result; drag the slider at the bottom to fade between them.",
      "Click the lit button again to turn comparison off.",
    ],
    tips: ["After a crop, the original is the same cropped area of the source, so the comparison is always like for like."],
    guide: manual("61-the-viewer"),
  },
  crop: {
    title: "Crop",
    what: "Keeps only the area you draw, so every filter works on that area only (and faster). The pixels are copied exactly.",
    steps: [
      "Click ⛶ Crop (or press C).",
      "Drag a box on the image. Hold Shift for a square. Esc cancels.",
      "When you let go, a Crop step is added to the chain and the viewer zooms to the area.",
      "Click ⤢ Full image (or press G) to see the whole image with the box drawn on it, and ↩ Back to crop to return.",
    ],
    tips: ["To change a crop, select its step and click Draw crop on image, or edit X, Y, Width and Height.", "Crop before AI super resolution on large images."],
    guide: manual("75-cropping"),
  },
  macroblocks: {
    title: "Macroblocks, QP and motion vectors",
    what: "Shows how the encoder coded each 16×16 block of the current video frame. It only reads the video and changes no chain.",
    steps: [
      "Click ▦ MB (or press M) with a video selected.",
      "Type colours each block: red intra (coded from scratch), blue forward, green backward, purple bi, yellow direct, grey skip (copied).",
      "QP is a heat map of the quantiser: blue keeps more detail, red less.",
      "MV draws motion vectors (yellow forward, cyan backward); Grid draws the block grid.",
      "Hover a block to read its position, class and QP. Press M or ✕ to close.",
    ],
    tips: ["Frames and areas with intra blocks and a low QP carry the most real detail: pick those for enhancing or averaging."],
    guide: manual("63-video-macroblocks-qp-and-motion-vectors"),
  },
  frameStrip: {
    title: "Frame strip",
    what: "Moves through a video frame by frame and sets the frame range a chain works on.",
    steps: [
      "Click ◀ ▶ (or press J and L; hold Shift for 10 frames) to step, or drag the slider.",
      "Read the frame's type (I, P or B), time and size. Click the coloured bar to jump: red I-frames usually have the best quality.",
      "For multi-frame filters, go to the first frame and click [ In, then to the last frame and click Out ]. The range is shaded yellow.",
    ],
    tips: ["A range can hold up to 600 frames. Frame numbers are positions in the decoded stream, so frame 1234 is always the same frame."],
    guide: manual("62-video-the-frame-strip"),
  },

  // Tools tabs ----------------------------------------------------------------------------------------
  "tab-enhance": {
    title: "Enhance",
    what: "Builds chains of filters that make the image clearer, applied in order from the original. Every chain can be rendered, verified bit for bit and exported.",
    steps: [
      "Click Start enhancing (or ＋) to make a chain on the selected item.",
      "Click + Add filter and choose a filter; set its parameters below the step list.",
      "Click Save, then Render to record a result you will rely on.",
    ],
    guide: manual("7-enhance"),
  },
  "tab-authenticate": {
    title: "Authenticate",
    what: "Runs analyses that look for editing, re-saving, generation by AI and the source camera. Each analysis reads the original file, never a preview.",
    steps: [
      "Run the Smart Report first to see where to look.",
      "Run the analyses in each stage, in order. Click a row that has run to show its map.",
      "Open a result under History and read How to read this before drawing conclusions.",
    ],
    guide: manual("9-authenticate"),
  },
  "tab-measure": {
    title: "Measure",
    what: "Takes heights, distances and speeds from points you click on the image, each with a 95 % interval.",
    steps: ["Choose a method.", "Pick each set of points on the image and fill in the known values.", "Click Measure."],
    guide: manual("10-measure"),
  },
  "tab-video": {
    title: "Video & sync",
    what: "Extracts clips and frames, finds scene changes and repeated frames, compares items and puts several cameras on one timeline.",
    guide: manual("13-video-and-synchronisation"),
  },
  "tab-intel": {
    title: "Detect & redact",
    what: "Finds and tracks objects, reads number plates for your review, and makes redacted copies for disclosure. Everything runs on this computer.",
    guide: manual("14-detection-plates-and-redaction"),
  },
  "tab-case": {
    title: "Case",
    what: "Case details, tags and bookmarks, chain of custody, search, duplicates, export packages, legal hold and batch conversion.",
    guide: manual("15-case-management"),
  },
  "tab-audit": {
    title: "Audit & review",
    what: "The tamper-evident log of every action in the case, the independent reviewer and case notes.",
    guide: manual("11-audit-and-independent-review"),
  },

  // Enhance ----------------------------------------------------------------------------------------
  chains: {
    title: "Chains",
    what: "A chain is the source (an image, or a frame or range of a video) followed by filters applied in order. You can keep several chains per item to compare approaches.",
    steps: [
      "Pick a chain from the drop-down to open it.",
      "＋ makes a new, empty chain (on video, starting at the current frame).",
      "⧉ duplicates the open chain, with its unsaved edits, to try a variation.",
      "🗑 removes the open chain (type a reason if you like). It is hidden, not deleted; Show removed chains brings it back.",
    ],
    guide: manual("71-creating-and-choosing-chains"),
  },
  chainSteps: {
    title: "Steps of the chain",
    what: "The filters of the open chain, in the order they run. The line at the top says whether the chain is unsaved, saved or rendered.",
    steps: [
      "Click a step to see the image as it is after that step; click Source to see the starting image.",
      "Use the checkbox to switch a step off without removing it.",
      "↑ and ↓ move a step; ✕ (or Del) removes it.",
      "↶ and ↷ (Ctrl+Z, Ctrl+Y) undo and redo edits since you opened the chain.",
      "Click Save when you are done; until then it says Unsaved changes.",
    ],
    tips: ["Badges: multi uses several frames, AI runs a learned model, gen can add detail, proposed was added by an agent and needs accepting."],
    guide: manual("72-adding-editing-reordering-and-removing-steps"),
  },
  addFilter: {
    title: "Add filter",
    what: "Adds a processing step to the chain, after the selected step (or at the end).",
    steps: [
      "Click + Add filter. A search box opens.",
      "Type part of a name, category or description (\"plate\", \"noise\", \"blur\"), or browse the categories. Recently used filters come first.",
      "Click a filter, or press Enter to add the first match. Click ? next to a filter to read how it works.",
      "Set its parameters below the step list. If it needs points or a box on the image, the viewer goes straight into drawing mode.",
    ],
    tips: ["Multi-frame filters are greyed out on still images: they need a video and a frame range."],
    guide: manual("72-adding-editing-reordering-and-removing-steps"),
  },
  stepNote: {
    title: "Note",
    what: "Your reason for using this step. It is printed next to the step in the report.",
    steps: ["Select the step and type why you used it, for example \"lift shadows to read the plate\".", "Click Save."],
  },
  justification: {
    title: "Justification",
    what: "Generative AI steps can add detail the camera never recorded, so each one needs a written reason before it can be accepted or exported.",
    steps: [
      "Write at least 20 characters: why the illustration is needed and what it must not be used to show.",
      "Click Save. The justification is logged and printed in the report.",
    ],
    tips: ["Results are watermarked \"ILLUSTRATIVE ONLY\" and cannot be measured on. Agents cannot write a justification."],
    guide: manual("78-ai-assisted-and-generative-steps"),
  },
  proposals: {
    title: "Proposed steps",
    what: "Steps added by the planner or an agent. They are left out of findings until an examiner accepts them.",
    steps: ["Look at each proposed step; edit, switch off or remove any you disagree with.", "Save the chain, then click Accept."],
    guide: manual("77-asking-the-planner"),
  },
  generative: {
    title: "Illustrative only",
    what: "This chain has a generative AI step, which can add detail the camera never recorded.",
    steps: ["Select each generative step and write its justification.", "Treat the output as an illustration: never read a plate or a face from it."],
    tips: ["For evidential enlargement from video, use Multi-frame super resolution instead."],
    guide: manual("78-ai-assisted-and-generative-steps"),
  },
  renderVerifyExport: {
    title: "Save, render, verify and export",
    what: "Turns the chain into a recorded result and proves it can be reproduced.",
    steps: [
      "Save stores the chain's steps and parameters.",
      "Render saves, runs the chain from the original (not the preview), stores the result losslessly and records its pixel hash. Do this for any result you will rely on.",
      "Verify re-runs the saved chain from the original with nothing cached and reports whether it reproduced bit for bit.",
      "Export PNG downloads the rendered result as a lossless PNG, checked against the recorded hash first. For a video range it exports the current frame.",
    ],
    tips: ["Export is off while the chain has unsaved changes, is not rendered, has unaccepted proposals, or has a generative step without a justification."],
    guide: manual("74-rendering-verifying-and-exporting"),
  },
  planner: {
    title: "Planner",
    what: "Tries several chains of classical filters for a goal, scores them for sharpness, contrast, noise and clipping, and creates the best two as chains for you to judge.",
    steps: [
      "Type a goal (\"make the plate readable\") or choose a workflow.",
      "Optionally click Pick region and click two corners around what matters; scores are then computed there only.",
      "For video, set a frame range on a chain first if you want multi-frame methods tried.",
      "Click Plan. The best proposal opens with an Accept button; Use this accepts a candidate, Preview opens it to look first.",
    ],
    tips: [
      "The score is a ranking aid only. You decide whether a proposal is fit for purpose.",
      "Estimate blur looks for straight-line motion blur and suggests a length and angle for the Deblur filters.",
    ],
    guide: manual("77-asking-the-planner"),
  },

  // Authenticate ---------------------------------------------------------------------------------------
  smartReport: {
    title: "Smart Report",
    what: "A fixed set of checks on this item (metadata, provenance, copy-move; for JPEGs the quantisation tables, double compression and dimples; for video frame integrity and double encoding) that sorts it red, yellow or green.",
    steps: [
      "Click Run (or Re-run).",
      "Read the one-line summary and each reason below it. Hover a reason for its detail.",
      "Run the analysis named next to a reason to examine it properly.",
    ],
    tips: ["Red: an inconsistency to examine first. Yellow: a processing history that limits what can be said. Green: no check found anything. A colour is never a finding."],
    guide: manual("91-smart-report-and-triage"),
  },
  analyses: {
    title: "Analyses",
    what: "The analyses that apply to this item, grouped in the order an examination usually follows: File, Global, Camera, Local, AI / deepfake, Geometric.",
    steps: [
      "Click a stage heading to fold or unfold it. It shows how many analyses have run and a light (red if any raised a warning).",
      "Click ? on an analysis to read what it does; click ⚙ to change its settings.",
      "Click Run. The light turns red (warning raised), green (no warning) or stays grey (not run).",
      "Click a row that has run to show its map in the viewer; Back to image returns.",
    ],
    guide: manual("92-running-an-analysis"),
  },
  history: {
    title: "History",
    what: "Every analysis run on this item, newest first, with its summary, flags, maps and findings.",
    steps: [
      "Click a run to open it; its first map is shown in the viewer.",
      "Click a map thumbnail to show that map.",
      "Open How to read this for the reading guide before drawing conclusions.",
    ],
    tips: ["Amber flags are inconsistencies worth explaining; blue flags are context."],
    guide: manual("92-running-an-analysis"),
  },
  references: {
    title: "Camera references",
    what: "A camera's sensor fingerprint (PRNU), built from images known to come from it, used to test whether a questioned image came from that camera.",
    steps: [
      "Add 20 or more flat, bright, unsaturated images from the camera (sky, a white wall) to the case, at full resolution and the same orientation.",
      "Click New reference, give it a name (and the make and model if known), tick the known images and click Build.",
      "On the questioned image, choose the reference under Camera identification (PRNU) and click Run.",
    ],
    tips: ["PCE above 60 is consistent with the reference camera."],
    guide: manual("94-camera-references-prnu"),
  },
  metadata: {
    title: "Metadata, JPEG structure and container",
    what: "The raw facts read from the file: EXIF and other metadata fields, JPEG markers and tables, or the video container.",
    steps: ["Click a heading to open it.", "Compare dates, software and camera fields with what the item is said to be."],
    tips: ["Metadata is easy to edit: it can support authenticity but never prove it."],
    guide: manual("93-the-analyses"),
  },

  // Measure ---------------------------------------------------------------------------------------------
  measure: {
    title: "Measure",
    what: "Takes a measurement from points you click on the image, with a 95 % interval from your clicking (and survey) uncertainty.",
    steps: [
      "Choose the method. Read its description and, under Assumptions and reference, what it assumes.",
      "If the camera has a wide lens, correct lens distortion in a chain first and tick Measure on the result.",
      "For each field, click Pick and click on the image. Lines take two clicks each. Redo starts a field again; +1 adds another line or point.",
      "Fill in the known values, the clicking uncertainty (1 pixel is typical when zoomed in) and, where shown, the survey uncertainty.",
      "Optionally give it a label, then click Measure.",
    ],
    tips: ["Results warn when the geometry is unstable or the control points fit poorly.", "You cannot measure on a chain that has a generative AI step."],
    guide: manual("10-measure"),
  },
  measureResults: {
    title: "Results",
    what: "Every measurement on this item, newest first: value, 95 % interval, whether it was taken on the original or an enhanced result, and any warning.",
    guide: manual("10-measure"),
  },

  // Audit ------------------------------------------------------------------------------------------------
  auditLog: {
    title: "Audit log",
    what: "Every action in the case, newest first, with who did it (agents are marked), when, and the output hash. Each entry is chained to the one before by its hash.",
    steps: [
      "Read the status line: \"Log intact\", or \"Hash chain BROKEN at entry n\" if the log was altered.",
      "Click the copy button next to a hash to copy it in full.",
    ],
    guide: manual("11-audit-and-independent-review"),
  },
  review: {
    title: "Independent review",
    what: "A reviewer that re-hashes the originals, checks the log, re-runs every rendered chain twice, re-runs analyses and measurements, checks model files, and flags generative, unjustified or unaccepted steps. It changes nothing but its own logged review.",
    steps: [
      "Click Run reviewer (or Review again) before you write a report.",
      "Read the verdict: PASS, WARN (points the report must explain) or FAIL (resolve before reporting).",
      "Passed checks are hidden; click Show passed checks to see them.",
    ],
    guide: manual("11-audit-and-independent-review"),
  },
  notes: {
    title: "Case notes",
    what: "Free-text notes on the case. They are logged and printed in the report.",
    steps: ["Type the note and click Add."],
    guide: manual("11-audit-and-independent-review"),
  },

  // Video & sync -------------------------------------------------------------------------------------------
  clip: {
    title: "Extract clip",
    what: "Cuts part of the video into a new evidence item linked to the original, or saves its frames as lossless PNG files.",
    steps: [
      "Type the first and last frame, or move to them and click = current.",
      "Choose a mode: lossless (FFV1, exact frames), stream copy (no re-encoding, but cuts only at key frames so it may start earlier) or H.264 (for playback).",
      "Click Extract as new item. The record shows the frames you asked for and the frames you got.",
      "Click ⤓ Frames as PNG (ZIP) for every frame in the range as lossless PNG, with a manifest of frame numbers, times and hashes.",
    ],
    guide: manual("131-clips-frames-and-contact-sheets"),
  },
  scenes: {
    title: "Scene changes, repeated frames, contact sheet",
    what: "Lists frames where the picture changes sharply and frames that repeat the one before, and builds a contact sheet of evenly spaced frames.",
    steps: ["Click Scan to list scene changes and repeated frames.", "Click Contact sheet to make an overview image of 12 frames."],
    tips: ["These are leads to look at, not findings: recorders repeat frames routinely."],
    guide: manual("131-clips-frames-and-contact-sheets"),
  },
  compareItems: {
    title: "Compare with another item",
    what: "Measures how alike this frame is to the same frame of another item (MSE, PSNR, SSIM) and shows a difference map.",
    steps: ["Move to the frame to compare.", "Choose the other item and click Compare. The two are aligned first, in case one is shifted."],
    guide: manual("131-clips-frames-and-contact-sheets"),
  },
  sync: {
    title: "Multi-camera synchronisation",
    what: "Records how each recording's time maps onto one case timeline, with the method and an uncertainty. Nothing in the files changes.",
    steps: [
      "Select the recording you trust most and choose \"this is the reference recording\" (add its start time if you know it).",
      "Select each other recording and choose a method: on-screen clock, same event, audio or brightness cross-correlation, or manual offset.",
      "Fill in what the method asks for and click Record synchronisation.",
      "Show all cameras at this moment builds one image with the nearest frame of every camera.",
    ],
    tips: ["A weak automatic match must be confirmed with an event.", "Sound travels about 3 ms per metre: if the cameras are at very different distances, prefer an event or brightness."],
    guide: manual("132-synchronising-cameras"),
  },

  // Detect & redact ----------------------------------------------------------------------------------------
  detect: {
    title: "Detect and track objects",
    what: "Finds objects such as cars and people, joins them into tracks on video, and optionally reads number plates.",
    steps: [
      "Type the classes to find (for example car,person) and the minimum score. Every n frame(s) sets how often to look (0 uses the hardware profile).", "Tick read plates if you want number plates read, and choose the country format.",
      "Click Run detection. It can take a while on long video.",
      "Click Show boxes at frame to draw the detections on the current frame.",
    ],
    tips: ["The line above shows the hardware profile, which decides the detector size and how many frames are examined."],
    guide: manual("141-detecting-and-tracking-objects"),
  },
  tracks: {
    title: "Tracks",
    what: "Detections joined from frame to frame. A track number only means the boxes overlapped; it does not prove it is the same object.",
    steps: [
      "Check each track and mark it ✓ (confirmed) or ✕ (rejected).",
      "▦ adds a redaction region that follows the track; ▭ covers only a vehicle's plate zone.",
      "⤓ CSV exports the tracks.",
    ],
    guide: manual("141-detecting-and-tracking-objects"),
  },
  plates: {
    title: "Plate review queue",
    what: "Every plate the machine read, with the rectified plate image, its best reading, confidence and alternatives. Nothing counts until you act on it.",
    steps: [
      "Tick show every item in the case to review plates from every item, not only this one.", "Click Confirm if the reading is right.",
      "If it is wrong, type the right text and click Correct (the machine reading is kept in the record).",
      "Click Reject if the plate cannot be read.",
      "Search plates with * (any characters) and ? (one character), for example 12*67, and click Find.",
    ],
    tips: ["Small or blurred plates are often misread by the machine: read them yourself or reject them."],
    guide: manual("142-reviewing-plate-readings"),
  },
  redaction: {
    title: "Redaction",
    what: "Makes a new, linked copy with faces, plates or areas obscured, then checks every frame of it.",
    steps: [
      "Add regions: set x, y, w, h and click + Box to hold a rectangle from the current frame; ▦ and ▭ on a track follow it. Tick faces (auto) and plates (auto) to find them on every frame.",
      "Choose the method (pixelate, blur or solid) and, for video, what to do with the audio.",
      "Click Preview frame to see the current frame redacted.",
      "Click Render redacted copy.",
    ],
    tips: ["The check reports problems; it does not prove the copy is safe. Always play the redacted copy through before release."],
    guide: manual("143-redacting-a-video-or-image"),
  },

  // Case tab ---------------------------------------------------------------------------------------------
  caseDetails: {
    title: "Case details",
    what: "Case number, legal authority (warrant, order), description and status. They are printed in the report.",
    steps: ["Fill in the fields and click Save details."],
    guide: manual("15-case-management"),
  },
  tags: {
    title: "Tags and bookmarks",
    what: "Labels on an item, and bookmarks on a frame or range of frames with a note.",
    steps: [
      "Type tags separated by commas and click Save.",
      "To bookmark, move to the frame, type a label and click ★ Add.",
      "Click remove next to a bookmark to delete it.",
    ],
    guide: manual("15-case-management"),
  },
  custody: {
    title: "Chain of custody",
    what: "Acquisition, verification, downloads, exports and disposal are recorded automatically. Record transfers of the exhibit yourself.",
    steps: ["Choose the event (transferred, received, returned…) and fill in from, to, location and notes.", "Click Record event."],
    guide: manual("15-case-management"),
  },
  members: {
    title: "Who can open this case",
    what: "The people who can open this case when sign-in is on, and their role in it.",
    steps: ["Type a user name, choose a role and click Add.", "Click remove to take someone off the case (administrators only)."],
    guide: ["deployment", "sign-in-for-a-shared-server"],
    guideLabel: "Read more in Installation and settings",
  },
  search: {
    title: "Search all cases",
    what: "Searches names, filenames, hashes, tags, bookmarks and metadata across every case you can open.",
    steps: ["Type what you are looking for and click Search.", "Click a hit to open its case."],
    tips: ["Searches are recorded in the audit log."],
    guide: manual("15-case-management"),
  },
  duplicates: {
    title: "Duplicates",
    what: "Finds identical files (same SHA-256) and near duplicates (pictures that look the same after resizing or recompression) in this case.",
    steps: ["Click Find duplicates."],
    tips: ["A near duplicate is a lead to compare, not a finding."],
    guide: manual("15-case-management"),
  },
  exportPackage: {
    title: "Export package",
    what: "A ZIP of the case's originals and results with a manifest of SHA-256 and SHA-512 hashes, for handing over to someone else.",
    steps: [
      "Type the purpose and the recipient.",
      "Tick include the PDF report if you want it inside.",
      "Click Build package, then download it from the list.",
    ],
    tips: ["The recipient can check every file against the manifest."],
    guide: manual("15-case-management"),
  },
  integrity: {
    title: "Integrity, legal hold and retention",
    what: "Checks every original in the case, and controls when the case may be disposed of.",
    steps: [
      "Click ✓ Verify all hashes to re-hash every original in the case.",
      "Type the authority or reason and click Place hold (or Lift hold).",
      "Choose a Retain until date and click Save.",
    ],
    tips: ["Only an administrator can dispose of a case, only without a legal hold, after the retention date, and only by typing its case number."],
    guide: manual("15-case-management"),
  },
  batch: {
    title: "Batch conversion",
    what: "Converts a whole folder of recorder files at once. Inputs are only read; outputs are never overwritten.",
    steps: [
      "Type the input folder with the recorder's files and a new or empty output folder (paths on the Lucida server).",
      "Click Scan to see what each file is (read from its contents, not its name).",
      "Choose the method (auto is right in most cases), the output (copy keeps the recorder's frames, H.264 plays everywhere, FFV1 is lossless), optionally a segment length in seconds, and whether to also add the files to this case.",
      "Click Convert all. Follow it under Batches.",
    ],
    tips: ["manifest.json, manifest.csv and manifest.json.sha256 are written in the output folder at the end."],
    guide: manual("161-converting-a-whole-recorder-export"),
  },
  batches: {
    title: "Batches",
    what: "Every batch conversion of this case and its progress.",
    steps: ["Click a batch's name to see each file's status.", "Use pause, resume, cancel and retry failed as needed."],
    guide: manual("161-converting-a-whole-recorder-export"),
  },
} satisfies Record<string, HelpContent>;

export type HelpTopicId = keyof typeof HELP_TOPICS;

// Filters, analyses and measurements ------------------------------------------------------------------

/** Start of the algorithm guide's heading for each filter and analysis (the guide opens at the first
 * heading whose id starts with it). Filters and analyses have separate maps: their ids can coincide
 * ("geometry.perspective" is both a filter and an analysis). */
const FILTER_ANCHOR: Record<string, string> = {
  "exposure.levels": "51-levels",
  "exposure.brightness_contrast": "52-brightness",
  "exposure.curves": "53-curves",
  "exposure.clahe": "54-local-contrast",
  "exposure.histogram_equalization": "55-histogram",
  "color.channel_gains": "56-colour-balance",
  "color.grayscale": "57-greyscale",
  "color.invert": "57-greyscale",
  "exposure.range_expand": "58-video-range",
  "exposure.low_light": "59-low-light",
  "geometry.crop": "62-crop",
  "geometry.flip": "62-crop",
  "geometry.rotate": "63-rotate",
  "geometry.resize": "64-resize",
  "geometry.aspect_ratio": "64-resize",
  "geometry.perspective": "65-perspective",
  "geometry.lens_undistort": "66-lens",
  "geometry.deinterlace": "67-deinterlace",
  "annotate.mark": "68-annotation",
  "annotate.measure": "68-annotation",
  "denoise.median": "71-median",
  "denoise.gaussian": "72-gaussian",
  "denoise.bilateral": "73-bilateral",
  "denoise.nlm": "74-non-local",
  "denoise.fft_notch": "75-periodic",
  "sharpen.unsharp_mask": "76-unsharp",
  "deblur.wiener": "82-wiener",
  "deblur.richardson_lucy": "83-richardson",
  "deblur.tv": "84-total-variation",
  "deblur.blind": "86-blind",
  "deblur.variable": "87-variable",
  "stack.turbulence": "88-turbulence",
  "stack.stabilise": "91-stabilise",
  "stack.integrate": "92-frame-integration",
  "stack.pick_frame": "93-pick-frame",
  "stack.super_resolution": "94-multi-frame",
  "stack.denoise_temporal": "95-video-denoise",
  "ai.super_resolution": "101-ai-super",
  "ai.realesrgan": "102-ai-enhance",
  "redact.faces": "103-face",
};

const ANALYSIS_ANCHOR: Record<string, string> = {
  "file.metadata": "111-still-images",
  "file.qt_database": "111-still-images",
  "tamper.ela": "121-error-level",
  "tamper.jpeg_ghost": "122-jpeg-ghost",
  "tamper.double_jpeg": "123-aligned",
  "tamper.nonaligned_grid": "124-non-aligned",
  "tamper.copy_move": "125-clone",
  "tamper.noise_map": "126-noise",
  "tamper.jpeg_dimples": "127-jpeg-dimples",
  "tamper.luminance_gradient": "128-luminance",
  "tamper.prnu_map": "129-prnu",
  "tamper.fusion": "1210-fusion",
  "geometry.shadows": "1211-geometric",
  "geometry.reflections": "1211-geometric",
  "geometry.perspective": "1211-geometric",
  "camera.prnu": "13-camera-identification",
  "synthetic.provenance": "141-content",
  "synthetic.camera_traces": "142-camera-pipeline",
  "synthetic.generated": "143-generated",
  "synthetic.learned": "144-learned",
  "face.consistency": "15-face-swap",
  "video.double_encoding": "161-double-encoding",
  "video.frame_integrity": "162-frame-duplication",
};

/** Where a filter without its own section is explained, by category. */
const CATEGORY_ANCHOR: Record<string, string> = {
  Exposure: "5-enhancement-exposure",
  Colour: "5-enhancement-exposure",
  Geometry: "6-enhancement-geometry",
  Denoise: "7-enhancement-noise",
  Sharpen: "7-enhancement-noise",
  Deblur: "8-enhancement-deblurring",
  "Multi-frame": "9-enhancement-multi-frame",
  "AI-assisted": "10-ai-assisted",
  Annotate: "68-annotation",
  Frequency: "75-periodic",
};

const paramRows = (ps: ParamSchema[]): [string, string][] =>
  ps.filter((p) => p.help || p.label).map((p) => [p.label, p.help || ""]);

function algorithmGuide(anchor: string | undefined): [HelpDocId, string] | undefined {
  return anchor ? ["algorithms", anchor] : undefined;
}

export function filterHelp(f: FilterSchema): HelpContent {
  const needsPoints = f.params.some((p) => p.type === "points");
  const steps = [
    `Click + Add filter and choose ${f.name}. It is added after the selected step.`,
    ...(needsPoints ? ["If it asks for points or an area, click on (or drag a box on) the image; press Esc when done. Pick on image or Mark area does it again later."] : []),
    "Select the step and set its parameters below the step list; the preview updates as you change them.",
    "Click the step, then the step before it, to see what it changed (or use Swipe / Flip in the viewer).",
    "Save the chain, then Render to record the result.",
  ];
  const tips: string[] = [];
  if (f.input_kind === "stack") tips.push("Uses several frames: set a frame range with [ In and Out ] under the video first. Not available on still images.");
  if (f.ai) tips.push("Runs a learned model; its model and weights hash are printed in the report.");
  if (f.generative)
    tips.push("Generative: can add detail the camera never recorded. The result is watermarked \"illustrative only\", cannot be measured on, and needs a written justification.");
  const guide = algorithmGuide(FILTER_ANCHOR[f.id] ?? CATEGORY_ANCHOR[f.category]);
  return {
    title: f.name,
    what: f.description,
    steps,
    tips,
    params: paramRows(f.params),
    reference: f.reference,
    guide: guide ?? manual("21-filter-and-analysis-reference"),
    guideLabel: guide ? "Read how it works in the algorithm guide" : undefined,
  };
}

export function analysisHelp(a: AnalysisSchema): HelpContent {
  const needsPoints = a.params.some((p) => p.type === "points");
  const needsRef = a.params.some((p) => p.name === "reference_id");
  const steps = [
    ...(needsRef ? ["Choose a camera reference in the drop-down under the name (build one under Camera references first)."] : []),
    ...(needsPoints ? ["Click ⚙, then Pick on image, and click the points on the image as the setting describes. Press Esc when done."] : []),
    ...(a.params.length && !needsPoints ? ["Optionally click ⚙ to change its settings."] : []),
    "Click Run (Re-run once it has run). The light turns red if it raised a warning, green if not.",
    "Click the row to show its map in the viewer, and open the run under History for the summary, flags and findings.",
    "Open How to read this in the result before drawing a conclusion.",
  ];
  const tips: string[] = [];
  if (a.reading_guide) tips.push(a.reading_guide);
  if (a.ai) tips.push("Uses a learned model; flagged AI-assisted in the report.");
  if (a.unavailable) tips.push(a.unavailable);
  const guide = algorithmGuide(ANALYSIS_ANCHOR[a.id]);
  return {
    title: a.name,
    what: a.description,
    steps,
    tips,
    params: paramRows(a.params.filter((p) => p.name !== "reference_id")),
    reference: a.reference,
    guide: guide ?? manual("93-the-analyses"),
    guideLabel: guide ? "Read how it works in the algorithm guide" : undefined,
  };
}

const MEASURE_ANCHOR: Record<string, string> = {
  height: "101-height-by-single-view",
  distance: "102-distance-on-a-plane",
  speed: "103-speed",
  camera_height: "104-height-by-camera",
};

export function measureHelp(kind: string, m: MeasureMethod, fields: { label: string; help?: string }[]): HelpContent {
  const base = HELP_TOPICS.measure;
  return {
    ...base,
    title: m.name,
    what: m.description,
    params: fields.map((f) => [f.label, f.help ?? ""]),
    tips: [...m.assumptions.map((a) => `Assumes: ${a}`), ...base.tips],
    reference: m.reference,
    guide: manual(MEASURE_ANCHOR[kind] ?? "10-measure"),
  };
}

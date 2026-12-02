# Algorithms in Lucida, and why they were chosen

This document describes every algorithm Lucida runs: what it does, the parameters
an examiner controls, the published method it follows, and why it was chosen over the
alternatives. It is written for examiners who must explain a result in a report or in
court, for reviewers checking that work, and for developers changing the code.

It describes version 0.3 as it is on `main`. Where a value is quoted (a threshold, a
default, a window size), it is the value in the code; the file is named so you can check.
The companion [user manual](user-manual.md) explains how to operate the software.

Contents

1. [Principles behind every choice](#1-principles-behind-every-choice)
2. [Evidence integrity: hashing, storage and the audit log](#2-evidence-integrity-hashing-storage-and-the-audit-log)
3. [Decoding images and video](#3-decoding-images-and-video)
4. [The processing chain engine](#4-the-processing-chain-engine)
5. [Enhancement: exposure and colour](#5-enhancement-exposure-and-colour)
6. [Enhancement: geometry](#6-enhancement-geometry)
7. [Enhancement: noise reduction and sharpening](#7-enhancement-noise-reduction-and-sharpening)
8. [Enhancement: deblurring](#8-enhancement-deblurring)
9. [Enhancement: multi-frame methods](#9-enhancement-multi-frame-methods)
10. [AI-assisted steps](#10-ai-assisted-steps)
11. [Authentication: file structure and metadata](#11-authentication-file-structure-and-metadata)
12. [Authentication: compression, copy-move, noise and geometric analyses](#12-authentication-compression-copy-move-noise-and-geometric-analyses)
13. [Camera identification (PRNU)](#13-camera-identification-prnu)
14. [Synthetic media: provenance, camera traces, learned detectors](#14-synthetic-media-provenance-camera-traces-learned-detectors)
15. [Face-swap and face-edit checks](#15-face-swap-and-face-edit-checks)
16. [Video authentication](#16-video-authentication)
17. [Measurement: height, distance, speed](#17-measurement-height-distance-speed)
18. [Recorder (DVR) exports](#18-recorder-dvr-exports)
19. [Built-in agents: triage, planner, reviewer](#19-built-in-agents-triage-planner-reviewer)
20. [How detector accuracy is measured](#20-how-detector-accuracy-is-measured)
21. [Performance, determinism and the job queue](#21-performance-determinism-and-the-job-queue)
22. [Case work: custody, duplicates, search, export packages](#22-case-work-custody-duplicates-search-export-packages--forensiccaseworkpy)
23. [Video operations](#23-video-operations--forensicvideoopspy)
24. [Multi-camera synchronisation](#24-multi-camera-synchronisation--forensicsyncpy)
25. [Detection, tracking and licence plates](#25-detection-tracking-and-licence-plates--forensicintel)
26. [Redaction and verification](#26-redaction-and-verification--forensicredactionpy)
27. [Batch conversion, command line, hardware profiles and sign-in](#27-batch-conversion-command-line-hardware-profiles-and-sign-in)
28. [References](#28-references)

---

## 1. Principles behind every choice

Six rules decided which algorithm went in where several could have. They recur
throughout the document, so they are stated once here.

**1. Reproducible to the bit.** A second examiner, or the same examiner a year later,
must get exactly the same pixels from the same original and the same chain. Every filter
is a pure function of its input and parameters; work is spread over CPU cores only by
splitting it into independent pieces whose results cannot depend on which thread computed
them, the graphics card is used for a model only after it reproduces that model's output
exactly, and random sampling uses fixed seeds (section 21). This rules out methods whose output depends on random
initialisation or on hardware, and it is why the report can say "reproduced bit for bit".

**2. Published, citable and explainable.** Each step must be explainable to a court in a
paragraph and traceable to a peer-reviewed paper or a textbook. ASTM E2825, SWGDE and the
former SWGIT guidelines all ask that a method be documented, repeatable and generally
accepted. Every filter and analysis carries its reference, which is printed in the report.
Between two methods of similar quality, the one an expert witness can describe from first
principles wins.

**3. Classical first, AI second.** Model-based methods recover only what the camera
recorded. Learned methods can predict detail that was never there. Learned steps are
allowed only where a classical method cannot do the job, are labelled "AI" everywhere, and
those that can invent detail ("generative") are walled off (section 10).

**4. "Consistent with", never "proves".** An authentication method measures a trace that
a manipulation usually leaves. Its absence does not prove authenticity and its presence
has innocent explanations. Every analysis reports what it measured, the threshold, its
validated accuracy and a reading guide, and no single score is presented as a verdict.

**5. Offline and licence-clean.** Lucida runs on air-gapped lab machines and is
meant to be used commercially. Methods that need a network service, or published code and
weights that carry research-only or non-commercial licences, are not bundled.

**6. Fast enough on a lab workstation.** Filters use every CPU core and the learned models
use the graphics card when it reproduces results exactly; intermediate results and decoded
frames are kept in RAM. Where a faster approximate method and an exact one exist, the exact
one was chosen if it stayed interactive on a typical image. Section 21 describes how speed is
gained without giving up rule 1.

---

## 2. Evidence integrity: hashing, storage and the audit log

### 2.1 Hashing at ingest (`forensic/store.py`)

**What it does.** While a file is copied into the store it is read once in 1 MB chunks and
fed to SHA-256 and MD5 at the same time. The copy is saved under its SHA-256 name and its
permissions are set to read-only. "Verify original" re-reads the stored file and compares
both the hash and the read-only flag.

**Why SHA-256 and MD5.** SHA-256 is the integrity hash: no practical collision is known
and it is the hash NIST and most forensic standards now recommend. MD5 is broken for
collision resistance but is still what many lab systems, disclosure schedules and older
tools quote, so it is recorded too, for cross-reference only. SHA-1 was not used: it is broken and adds nothing MD5 does not for
cross-reference. Computing both in one pass costs nothing extra in disk reads.

**Why content addressing.** Storing a file under its own hash means two copies of the same
evidence are stored once, a stored file cannot be silently replaced without its name no
longer matching its content, and every derived output can name exactly what it came from.

### 2.2 Write-once originals and derived outputs

Originals are never opened for writing after ingest. Every result (a rendered chain, an
analysis map, a converted recorder export) is a new, content-addressed file in `derived/`
or a new evidence item linked to its source. This is the "work on a copy" rule of every
forensic guideline, enforced by the code rather than by procedure.

Removing an evidence item or a chain from a case is a logged hide, not a deletion. The row
gets a `removed` record (who, when, an optional reason of up to 500 characters), the audit
log gets an `evidence.remove` or `chain.remove` entry, working copies and chains of a removed
item are hidden with it, and the stored original is untouched. **Restore** clears the record
and logs `evidence.restore` or `chain.restore` (a chain of a removed item comes back only with
its item). Only a human examiner can do either. A real delete was rejected
because the case record must still show everything that was received, including what was
later set aside and why; the report lists removed items in its evidence section.

### 2.3 The hash-chained audit log (`forensic/audit.py`)

**What it does.** Every action (ingest, chain edit, render, analysis, measurement, export,
review, note) is appended as a row containing the actor, the action, its parameters, the
hash of its output and the hash of the previous row. The row's own hash is the SHA-256 of
the canonical JSON of all those fields. The first row chains to 64 zeros.
`verify()` recomputes every hash from the start; editing or deleting any row breaks the
chain at that row and the Audit tab says where.

**Alternatives considered.**

| Option | Why not chosen (for now) |
|---|---|
| Plain database table with "no delete" permissions | Anyone with file access to the database can still edit rows undetected. |
| Database triggers that reject updates | Same weakness; also tied to one database engine. |
| A Merkle tree or blockchain | Detects the same tampering as a linear hash chain for a single-writer log, with far more machinery. |
| RFC 3161 trusted timestamps | Needs a timestamping authority, which an offline lab does not have. It can be added on top of the chain head later. |

A linear hash chain is the simplest structure that makes tampering evident, it verifies in
one pass, and it is easy to explain: "each entry contains a fingerprint of the one before".
It does not stop someone who can rewrite the whole log from rebuilding a consistent chain.
The countermeasure is to keep a copy of the latest entry's hash outside the system (in the
case file, or in a report already disclosed), so a later rewrite contradicts it.

### 2.4 Pixel hashes and chain hashes (`forensic/graph.py`)

A chain's result is identified by the SHA-256 of its 8-bit output pixels plus the array's
shape: exactly what an examiner sees and exports, independent of the PNG encoder. The chain
itself is identified by the SHA-256 of its normalised JSON (source file hash, every
filter's id, version and parameters). Hashing pixels rather than files means a result can be
re-checked even if the PNG library later changes its compression.

---

## 3. Decoding images and video

### 3.1 Still images (`forensic/media.py`)

Images are decoded by OpenCV, with Pillow as the fallback for GIF and WebP variants OpenCV
cannot read. Two common conveniences are deliberately **off**:

- **No EXIF auto-rotation.** The pixels are shown as stored. A rotation flag is a
  metadata claim that can be wrong or edited, and rotating silently would change the pixel
  grid that the JPEG analyses depend on. Rotate with the Rotate filter if needed; the step
  is then recorded.
- **No colour management.** Embedded ICC profiles are not applied, so pixel values in
  the inspector are the values in the file.

Pixels are converted to 32-bit floating point in the range 0 to 1 and every filter works in
that space; results are rounded back to 8 bits only for display, hashing and export. Working
in float avoids the rounding and clipping that accumulate when each step of an 8-bit chain
re-quantises.

### 3.2 Video

Video is decoded by FFmpeg. A frame is selected by its **decoded frame index**
(`select=between(n,start,end)` with pass-through timing), not by timestamp. Seeking by time
is approximate on long-GOP and variable-frame-rate recordings, which are common in CCTV;
seeking by index always returns the same frame. Frame types (I, P, B), key flags,
timestamps and packet sizes come from `ffprobe -show_frames`.

**Frame cache.** Decoding frame n means decoding everything since the previous key frame, so
decoding one frame at a time while stepping through a video is slow. Decoded 8-bit frames are
kept in RAM (an eighth of memory, at most 16 GB, by default) keyed by the file's SHA-256 and the
frame index, and a miss decodes a window of 48 frames ahead at once. Cached frames are
byte-identical to a fresh decode; "Verify", the reviewer and the report bypass the cache and
decode again from the original. FFmpeg writes straight into the result array, and 8-bit values
are converted to float by a 256-entry lookup table that gives exactly the same numbers as the
division, in one pass.

**Self-contained evidence.** Playlist and concat formats (HLS, DASH, concat lists) are
refused at ingest, because they make FFmpeg read other files: the decoded pixels would not
come from the hashed original.

**Why FFmpeg.** It decodes almost every codec and container in use, including several
proprietary DVR formats, it is open source, and its exact version is recorded in every
report so a decode can be repeated. Commercial SDKs from DVR vendors were not used: they
are closed, platform-specific, and their output cannot be independently checked.

### 3.3 Macroblocks, QP and motion vectors (`forensic/codecview.py`)

The **▦ MB** view shows how the encoder coded each 16×16 macroblock of a frame. Nothing is
estimated: everything is what FFmpeg's own decoder reports while decoding the original.

- **Block class and QP.** ffprobe is run with `-debug mb_type+qp` and one decoder thread, which
  prints one line per macroblock row for every decoded frame. ffprobe is used rather than the
  `ffmpeg` tool because it reads and decodes in a single thread, so no other thread's messages
  can land inside a grid (since FFmpeg 7 the `ffmpeg` tool runs demuxer, decoder and muxer in
  separate threads that share the log). MPEG-1/2, MPEG-4 Part 2 and H.263 decoders hold the last
  reference picture back and, at the end of the file, output it without printing its grid; for
  the file's last frames the video stream is therefore copied unchanged into its raw format with
  the stream's own start appended after its end, so the held-back picture is pushed out and
  printed. Those grids are used only if every frame both decodes report agrees in type and QP. In the grid, each cell is the block's quantiser followed by a
  type symbol (`libavcodec/mpegutils.c`). The symbols are grouped into intra (`I`, `i`, `A`,
  PCM), forward (`>`, and `G` global motion compensation), backward (`<`), bi (`X`), direct
  (`D`) and skip (`S`, `d`, `g`). A line is taken as a row only when it has exactly one cell per
  macroblock column, so other decoder log lines are ignored. Field-coded pictures report half
  the rows and are stretched over the frame. Frames are counted from the first decoded frame,
  so frame n is the same frame as everywhere else in Lucida. Because the decoder has to print
  every frame from the start, the frames from n onward are decoded in a window of 24 and kept
  in a cache of 2000 frames, so stepping forward is quick.
- **QP heat map.** The quantiser is mapped onto a fixed scale per codec (0-51 for H.264, 1-31
  for the MPEG family and H.263) with the Turbo colour map, so the same colour means the same
  QP on every frame and every file of that codec.
- **Motion vectors.** FFmpeg's `codecview` filter, with `+export_mvs`, draws forward and
  backward vectors separately on a black frame. Lucida uses those drawings as masks and
  colours them yellow (forward) and cyan (backward) over the real frame.

**Why the decoder's own data.** The point of the view is to show what the recording actually
contains: which regions were refreshed with new detail (intra, low QP) and which were copied
or predicted from other frames. Re-estimating motion with optical flow would show plausible
motion, not what the encoder coded. Parsing the bitstream with a separate tool (for example
a stream analyser) would duplicate a decoder that is already bundled, already recorded in
every report, and already used for the pixels themselves. The cost is that only codecs whose
FFmpeg decoder exports this information are covered: H.264, MPEG-1/2, MPEG-4 Part 2 and H.263,
but not H.265 or Motion JPEG. The view is read-only and changes no chain.

---

## 4. The processing chain engine

**What it does** (`forensic/graph.py`). An enhancement is a chain: a source (one evidence
file, optionally a frame or a frame range up to 600 frames) followed by an ordered list of
steps. Each step names a filter id, the filter's version and its parameters. Before running,
the chain is normalised: unknown parameters are rejected, defaults filled in, values
range-checked. A step pinned to a filter version this build does not provide is refused,
because re-running it would not reproduce the original result.

Single-image filters applied to a frame range run on every frame. Multi-frame filters
consume the whole range and return either a range (stabilise) or one image (integrate,
super resolution, pick frame).

**Caching.** Intermediate results are kept in a memory cache keyed by the hash of the chain up
to that step, bounded by size (a quarter of RAM, at most 32 GB, by default; up to 256 entries;
a single result larger than half the budget is not kept). Changing step 5 re-uses steps 1 to 4.
On a frame range, a single-image filter runs on the frames in parallel. The cache is never used for "Verify reproducibility" or by the
reviewer, which always re-run from the original.

**Live preview versus render.** The live preview runs the same engine but is not stored or
audited and is never evidential. "Render result" runs the saved chain from the original,
stores lossless PNGs and records the output hash in the audit log.

**Why a linear chain.** It is what an examiner reads in a report: step 1, step 2, step 3.
Node graphs with branches (as in some commercial tools) are more flexible but harder to
read back. The document format allows branching later without breaking saved chains.

---

## 5. Enhancement: exposure and colour

All in `forensic/filters/exposure.py`. These are pointwise or near-pointwise operations that
change how values are displayed, not where structures are.

### 5.1 Levels

Maps the input range [black, white] linearly onto the output range, with a gamma curve in
between: `out = out_black + ((in − in_black)/(in_white − in_black))^(1/gamma) × (out_white − out_black)`.
Values outside the input range clip. *Why:* it is the standard, fully described tone
operation in every image tool and textbook (Gonzalez and Woods, ch. 3); gamma above 1 lifts
mid-tones without moving black or white.

### 5.2 Brightness and contrast

`out = (in − 0.5) × contrast + 0.5 + brightness`, clipped. Contrast scales around mid-grey so
a contrast change does not also brighten or darken the image overall.

### 5.3 Curves (monotone cubic)

A tone curve through examiner-set control points, interpolated with **PCHIP**
(Fritsch-Carlson monotone piecewise cubic), applied through a 4096-entry lookup table, to all
channels or one.

*Why PCHIP rather than a natural cubic spline:* an ordinary cubic spline can overshoot
between control points and become non-monotone, which would swap the order of two tones
(a darker object becoming lighter than a brighter one). That is a content change, not an
enhancement. PCHIP guarantees the curve never reverses, while staying smooth. Straight-line
segments (as in some tools) are monotone too but create visible kinks in gradients.

### 5.4 Local contrast (CLAHE)

Contrast-limited adaptive histogram equalisation (Zuiderveld 1994) applied to the
**lightness channel of CIE L\*a\*b\*** only. The image is split into tiles (default 8×8); each
tile's histogram is clipped at `clip_limit` times the average and redistributed, then
equalised; tile results are bilinearly blended.

*Why CLAHE:* it brings out detail in shadows and highlights at the same time, which a global
curve cannot. The clip limit stops it amplifying noise in flat areas, the main failure of
plain adaptive equalisation.
*Why on L\* only:* equalising R, G and B separately shifts hues; equalising lightness keeps
colours. *Alternatives:* Retinex methods (MSR, MSRCR) give similar results but have more
parameters and a less direct explanation; local Laplacian filtering is better at avoiding
halos but much slower and harder to describe; learned low-light enhancers (Zero-DCE and
similar) are not used because their output is not a documented function of the input.

### 5.5 Histogram equalisation

Global equalisation of L\*. Kept as the simple reference method; CLAHE is usually better.

### 5.6 Colour balance

Multiplies each channel by a gain. In "grey world" mode the gains make the image's mean
colour neutral (Buchsbaum 1980). *Why grey world:* it is the classic, one-line automatic
white balance; it fails on scenes dominated by one colour, which is why manual gains are
also offered. Grey-edge and learned colour-constancy methods were not added: they do
better on benchmark scenes, but CCTV colour casts usually come from the camera's own
white balance, which the examiner can correct by eye against a known neutral object.

### 5.7 Greyscale or colour channel, and invert

Greyscale uses **Rec. 601 luma** (0.299 R + 0.587 G + 0.114 B), the weighting of the JPEG
and most CCTV pipelines, so the result matches the brightness the codec itself worked with.
With a colour (red, green or blue) selected instead of luma, the picture stays in colour and the
examiner chooses the action: **keep only this colour** (the other two channels are set to 0),
**remove this colour** (this channel is set to 0, the others are kept) or **show this channel as
grey** (the channel copied into all three, the only behaviour of version 1.0.0). Every action copies
or zeroes channel values exactly. Keeping or removing one channel helps when one channel carries
the detail or the clutter (for example red for a number plate under sodium light, or removing a
blue cast to read a mark). Chains saved with version 1.0.0 open as "show this channel as grey"
and reproduce. Invert is `1 − v`.

### 5.8 Video range to full range

Digital video is usually stored in **studio range** (ITU-R BT.601 and BT.709): black is 16 and
white 235 for brightness, 16 to 240 for colour. If a recorder export carries the wrong range flag,
or a player ignores it, the picture is shown without being stretched and looks washed out. The
filter maps 16→0 and 235→255 linearly on the luma (Y of YCbCr), and optionally scales the colour
channels about their centre by 255/224, then converts back to RGB.

*Why a fixed mapping rather than auto-levels:* the correction is a known property of the format,
not of the scene, so it is stated exactly and does not change with content. Auto-levels would
also stretch footage that is merely dark. On footage that is already full range the filter clips,
which the description warns about.

### 5.9 Low-light enhancement (illumination map)

Follows the **LIME** model (Guo, Li and Ling 2017): an image is reflectance times illumination,
so dividing by an estimate of the illumination brightens dark areas and leaves lit ones.

1. Illumination: the brightest of the three channels at each pixel (a lower bound on how lit that
   point was), smoothed with an edge-preserving bilateral filter (Tomasi and Manduchi 1998), then a
   Gaussian of the chosen smoothness (default 3 pixels).
2. Gain: illumination to the power −strength (default 0.8), capped at **max gain** (default 6×),
   applied equally to R, G and B so colour ratios are kept.
3. Shadow denoise: lifting the shadows lifts their noise, so non-local means (strength default 10)
   is blended in with weight 1 − 1/gain: lit areas stay as they were, the most brightened areas
   take the denoised result.

*Why LIME's structure, simplified:* LIME refines the illumination map by solving an optimisation;
the bilateral filter gives a very similar edge-aware map in closed form, which is deterministic,
fast and easy to explain. *Alternatives:* global gamma or levels lifts everything, so headlights
and lamps burn out before the shadows show detail; CLAHE (5.4) works on local histograms and
shifts colour less predictably; Retinex variants (MSRCR) add halos around bright lights; learned
low-light networks (Zero-DCE, EnlightenGAN, RetinexFormer) can hallucinate texture in the dark
areas and would need the generative-step controls. The filter changes local brightness, so its
description warns against judging lighting or colour from the result.

---

## 6. Enhancement: geometry

All in `forensic/filters/geometry.py`.

### 6.1 Interpolation, used by every resampling step

Rotate, resize, aspect ratio, perspective and lens correction each let the examiner choose
the interpolation: **nearest**, **bilinear**, **bicubic** (default) or **Lanczos (8×8)**.

- Nearest neighbour keeps original pixel values; use it when the result will be inspected
  pixel by pixel or measured.
- Bicubic is cubic convolution (Keys 1981; OpenCV uses the coefficient a = −0.75). It is the
  accepted default: sharper than bilinear without the ringing of Lanczos.
- Lanczos is sharpest but rings around high-contrast edges.

No interpolation adds detail; the descriptions in the app say so.

### 6.2 Crop and flip

Exact pixel copies; no resampling and no reference needed. Crop takes x, y, width and height
in pixels (0 for width or height means "to the edge").

### 6.3 Rotate

Rotations by 90, 180 and 270 degrees are exact array moves. Other angles are resampled about
the centre and the canvas is enlarged so no pixel is cut off.

### 6.4 Resize and aspect-ratio correction

Resize scales by independent horizontal and vertical factors (0.05 to 16). Aspect-ratio
correction rescales the width so the frame has the given display ratio; CCTV is often
stored with non-square pixels (for example 704×576 shown at 4:3), and measuring or
comparing faces without correcting it distorts proportions.

### 6.5 Perspective correction

The examiner clicks four corners (top-left, top-right, bottom-right, bottom-left) of a planar
object such as a plate or a document. The four point pairs define a **planar homography**
(Hartley and Zisserman, ch. 2 and 4), computed exactly from four points, and the image is
warped so the quadrilateral becomes a rectangle. The rectangle's size is the longer of each pair
of opposite sides unless given.

By default the **whole picture is kept**: every corner of the input is mapped through the same
homography and the canvas is enlarged to hold them, so nothing outside the marked area is lost
and the examiner decides whether to crop (tick *Crop to the marked area*, or add a Crop step).
Areas far from the plane stretch strongly and a corner beyond the plane's horizon has no finite
position, so the canvas is limited to three times the input (and 6000 pixels) on each side,
centred on the marked area. Version 1.0.0 always cropped; chains saved with it open with the
crop ticked and reproduce.

*Why a homography:* a plane seen by a pinhole camera is related to its front-on view by
exactly this transform, so the correction is geometrically exact for a flat object (it is
not for a curved one, such as a bent plate).

### 6.6 Lens distortion

Removes barrel and pincushion distortion with the **Brown-Conrady model** (Brown 1966, as
used in Zhang's 2000 calibration method): three radial coefficients k1 to k3 and two
tangential p1, p2, with the focal length given as a multiple of the image's larger side and
the principal point at the centre.

*Why Brown-Conrady:* it is the model OpenCV, MATLAB and photogrammetry software use, so
coefficients from a calibration of the same camera can be typed in directly. The division
model (Fitzgibbon) handles very strong fisheye distortion with fewer terms, but few CCTV
cameras need it and its coefficients cannot be exchanged with calibration tools.
Automatic estimation from straight lines (plumb-line methods) is a candidate for a later
version; for now the examiner adjusts k1 until straight edges look straight.

### 6.7 Deinterlace

Interlaced video stores two half-frames (fields) captured at different moments. Three
modes:

- **Field** keeps one field and fills the missing lines by averaging the lines above and
  below (line averaging). Every output frame then shows a single moment in time.
- **Blend** averages adjacent lines; smooth, but mixes two moments.
- **Split** stacks the two fields one above the other for inspection.

*Why line averaging and not a motion-adaptive deinterlacer (YADIF, BWDIF):* motion-adaptive
methods look at neighbouring frames and choose, pixel by pixel, whether to take a line from
another field. That gives a nicer picture but mixes information from different moments in a
way that depends on a motion detector's thresholds. For evidence, a frame that is one moment
in time, with interpolation that is trivial to explain, is the safer default (de Haan and
Bellers 1998 compare the families).

### 6.8 Annotation and measurement overlays

`forensic/filters/annotate.py`. Two steps draw on the picture as it is at that point in the chain,
so they go after any crop, rotation or perspective correction and land on the corrected picture.
Each mark is drawn as an anti-aliased coverage mask in one colour and blended over the picture;
pixels the mark does not cover keep their exact values.

- **Annotation**: an arrow, line, rectangle, circle (centre and a point on the edge), text, or a
  **zoom**: the marked area (rectangle or circle) copied, enlarged (nearest neighbour by default, so
  the original pixels show as blocks), placed in a corner (by default the one farthest from the
  area) and joined to its source by a line. The zoom factor is reduced if the copy would take more
  than half the picture. Add one step per mark. Text uses a TrueType font on the machine (Segoe UI
  or Arial on Windows, DejaVu Sans on Linux; Pillow's own font otherwise) with right-to-left
  shaping, so Hebrew and Arabic labels read correctly; the font can differ between machines, a
  re-run on the same machine is identical.
- **Measurement**: pairs of clicked points, each a measured line drawn with end ticks and labelled
  with its length (and optionally its angle from horizontal). Lengths are in pixels, or in real
  units when a reference of known length is marked: the scale is reference length / reference
  pixels. The printed uncertainty propagates a ±1 pixel clicking error at each of the four points
  (line and reference) in quadrature (GUM, JCGM 100:2008). *Limits:* a real-unit reading is only
  valid for lines in the same flat plane as the reference, seen front-on; straighten that plane
  with Perspective correction first. Heights and distances in a 3D scene belong to the Measure
  tab (section on photogrammetry), which models the camera.

---

## 7. Enhancement: noise reduction and sharpening

All in `forensic/filters/denoise.py`.

### 7.1 Median filter

Replaces each pixel by the median of its square neighbourhood (3 to 15 pixels). Removes
impulse ("salt and pepper") noise and dropped-pixel speckle while keeping edges (Tukey 1977).

### 7.2 Gaussian blur

Smooths with a Gaussian of the given sigma. Included mainly as a building block and for
reducing compression blocking before other steps.

### 7.3 Bilateral filter

Averages only neighbours that are close in both position and colour (Tomasi and Manduchi
1998), so it smooths flat areas while keeping edges. Fast and easy to explain; on heavy
noise it leaves a "cartoon" look, which is why non-local means is also offered.

### 7.4 Non-local means

For each pixel, averages pixels anywhere in a search window (default 21×21) whose surrounding
patch (default 7×7) looks similar, weighted by similarity (Buades, Coll and Morel 2005). The
OpenCV implementation used works in CIE L\*a\*b\* with separate strengths for lightness and
colour.

*Why NLM:* it is the strongest classical denoiser with a short, intuitive explanation
("average pixels whose neighbourhoods look alike"). *Alternatives:*

| Method | Assessment |
|---|---|
| BM3D (Dabov et al. 2007) | Usually 0.5 to 1 dB better than NLM on Gaussian noise, but slower, with more internal stages to explain, and its reference implementation carries a non-commercial licence. A clean-room implementation is a candidate for a later version. |
| Learned denoisers (DnCNN, FFDNet, NAFNet, Restormer) | Better on benchmarks, but they learn priors from training images and can remove or invent fine texture; treated like any other AI step, so not used as the default. |
| Wavelet thresholding | Simpler but clearly weaker on natural images. |

### 7.5 Periodic noise removal (FFT notch)

Interference patterns, scan lines and screen moiré are sharp peaks in the 2-D Fourier
spectrum. The filter takes the log-magnitude spectrum of the luma, divides it by a 5×5
median-filtered background, and marks as peaks the points more than `threshold` times the
median deviation above it, outside a protected centre (default 5 % of the spectrum, which
holds the image's real structure). Each peak is suppressed with a Gaussian notch, and the
same mask is applied to all three channels (Gonzalez and Woods, sec. 5.4).

*Why automatic peak finding:* manual notch painting (as in many tools) is subjective and hard
to record. Finding peaks by a stated threshold makes the step repeatable from its parameters.

### 7.6 Unsharp mask

Adds back `amount × (image − Gaussian-blurred image)`, optionally only where the difference
exceeds a threshold. It raises edge contrast; it does not recover detail and strong settings
create halos, as the app states. *Why:* it is the universal, transparent sharpening operator.
When the cause of softness is known (motion, defocus), deconvolution (section 8) is the
correct tool instead.

---

## 8. Enhancement: deblurring

All in `forensic/filters/deblur.py`. The three methods invert a **known** blur described by
a point-spread function (PSF). All arithmetic is NumPy FFT in 64-bit float, which is
deterministic; the three colour channels are independent and run in parallel.

### 8.1 The blur models

- **Motion**: a straight line of a given length and angle, drawn with 16 samples per pixel
  and bilinear splatting so non-integer lengths and angles are smooth.
- **Defocus**: a uniform disk of a given radius, anti-aliased by 8×8 supersampling.
- **Gaussian**: general softness of a given sigma.
- **Path**: a curved or uneven motion the examiner draws by clicking along it; the polyline is
  sampled at 1/16 px at constant speed and splatted bilinearly.
- **Streak**: the smear a small light left in the image, read from a box around it: the box's
  median is taken as background and three robust standard deviations above it as noise, faint
  pixels and specks not joined to the brightest blob are dropped. It is the measured blur, the
  way Levin et al. 2009 measured theirs.

Path and streak PSFs are placed with their centre of mass on the middle pixel, so the result is
not shifted.

The image is padded symmetrically by the PSF size before filtering so the FFT's wrap-around
does not ring at the borders.

### 8.2 Wiener deconvolution

`F = conj(H) / (|H|² + NSR) × G` in the frequency domain, where H is the PSF's transform
and NSR the noise-to-signal ratio (Wiener 1949; Gonzalez and Woods, sec. 5.8). NSR trades
sharpness for noise and ringing: raise it if the result looks grainy or rippled.

*Why:* it is the optimal linear inverse for a known blur and Gaussian noise, it is instant,
and it has one interpretable parameter. Plain inverse filtering (`G/H`) explodes at the
spectrum's zeros and is unusable on real footage.

### 8.3 Richardson-Lucy, with optional total variation

Iterative maximum-likelihood deconvolution for Poisson (photon) noise (Richardson 1972; Lucy
1974): each iteration re-blurs the estimate, compares it with the observed image and
corrects by the ratio. It keeps values positive and copes with low-light noise better than
Wiener. More iterations sharpen more and amplify noise; the optional total-variation term
(Dey et al. 2006) damps that noise while keeping edges.

*Why both Wiener and RL:* they fail differently. Wiener is fast and predictable; RL handles
dark, noisy footage better. Offering both, with the planner trying both, lets the examiner
compare.

### 8.4 Total-variation deconvolution

Finds the image x that minimises `‖k ∗ x − f‖² · μ/2 + TV(x)`: blurred by the PSF k it should
match the evidence f, and its total variation (the sum of gradient magnitudes, Rudin, Osher and
Fatemi 1992) should be small, which favours sharp edges and flat areas over noise and ripples.
μ is the inverse of the **regularisation** (default 0.002). It is solved with **FTVd** (Wang,
Yang, Yin and Zhang 2008): half-quadratic splitting introduces an auxiliary gradient field w;
each iteration shrinks the image gradient towards w in closed form, then solves for x exactly in
the frequency domain. A continuation raises the coupling β through 1, 2, 4 … 256 (9 stages), with
3 iterations per stage by default.

*Why:* on plates and text it gives much less ringing than Wiener and less noise than RL at the
same sharpness, because TV is the prior that best describes printed characters (flat strokes on
a flat background). FTVd solves every sub-problem exactly by FFT, so it is fast, has no step size
to tune and no random start, and gives the same result every run. *Alternatives:* gradient
descent on the TV objective is slow and needs a step size; primal-dual methods (Chambolle-Pock)
converge to the same minimum but need more parameters; RL with a TV term (8.3) is a heuristic
for Poisson noise rather than the TV minimiser. Like the others, it only recovers detail the
blur attenuated, not detail it destroyed.

### 8.5 Estimating motion blur (cepstrum)

"Estimate motion blur" suggests a length and angle for the motion PSF. A uniform linear blur
of length L puts periodic zeros in the spectrum, which appear in the **cepstrum** (inverse
FFT of the log spectrum) as a strong negative peak at distance L along the blur direction.
The code windows the luma (Hann), computes the cepstrum, and searches every angle from 0 to
179 degrees in 1-degree steps and every length from 3 to 60 pixels for the deepest value.
The strength reported is that depth in standard deviations; below about 4 means no clear
linear blur. The estimate is a suggestion, never applied automatically.

### 8.6 Blind deconvolution

`deblur.blind` estimates a spatially uniform kernel from the image, then removes it with
total-variation deconvolution (8.4). The estimate alternates, coarse to fine over scales
1/√2 apart, between a sharp edges-only image (minimising `‖k ∗ x − y‖² + λ‖∇x‖₀` by
half-quadratic splitting, Xu, Zheng and Jia 2013; Pan et al. 2014) and the least-squares kernel
that maps that image's gradients to the evidence's, solved by FFT, made non-negative, thresholded
at 5 % of its peak and stripped of specks. Gradients near the padded border are left out of the
kernel fit, since the FFT's wrap-around puts edges there that are not in the scene. There is no
random start, so a re-run gives the same kernel and image. On Levin et al.'s real camera shake it
scores 30.3 dB against 32.8 dB with the true kernel (see `docs/validation/deblur-benchmarks.md`).

### 8.7 Variable motion

`deblur.variable` handles motion blur that changes across the frame (a camera roll, a turning
vehicle). The examiner draws two or more short streaks; at each tile centre the motion vector is
the inverse-square-distance average of the streaks (each flipped to agree in direction with the
first), each overlapping tile is deconvolved by TV with its own straight-line PSF, and the tiles
are blended with sin² windows that sum to one (the overlapping-patch model of Hirsch et al. 2010).
A tile-wise blind version was tried and made images worse: tiles hold too few edges to estimate
a kernel from.

### 8.8 Turbulence removal

`stack.turbulence` (multi-frame) takes the per-pixel median of the frames as a steady reference,
warps every frame onto it with Farnebäck dense optical flow, fuses the warped frames (median by
default) and repeats once against the fused image; it then removes the remaining softness, a
Gaussian of the given sigma, by TV deconvolution (Zhu and Milanfar 2013 follow the same
register-fuse-deconvolve outline).

**Alternatives to known-PSF deconvolution.**

| Approach | Why not used |
|---|---|
| Randomised or learned blind deconvolution (Fergus 2006, Levin 2009, Krishnan 2011, SelfDeblur) | Results depend on a random start and can disagree between runs. The blind filter (8.6) is the deterministic L0 variant; for a PSF the examiner can state, prefer a light streak or a drawn path. |
| Learned deblurring (DeblurGAN, MPRNet, NAFNet) | Can produce convincing but invented edges and characters; unacceptable for plates and faces without the generative-step controls. |
| Radon-transform blur estimation | Works on the same spectral zeros as the cepstrum; the cepstrum gives length and angle in one search and is simpler to explain. |

---

## 9. Enhancement: multi-frame methods

All in `forensic/filters/multiframe.py`. They need a frame range on the chain's source.

### 9.1 Stabilise / register frames (ECC)

Aligns every frame to a reference frame by maximising the **enhanced correlation
coefficient** (Evangelidis and Psarakis 2008), optionally on a region of interest only (a
plate, a face). Motion models: translation, Euclidean (shift and rotation, default), affine,
homography. Defaults: up to 200 iterations, convergence epsilon 10⁻⁶. Frames that fail to
converge are left as they were and reported, never forced.

*Why ECC:*

| Method | Assessment |
|---|---|
| ECC (chosen) | Sub-pixel accurate, uses every pixel in the region (robust on low-texture CCTV where feature detectors find few points), invariant to brightness and contrast changes between frames, deterministic. |
| Feature matching (ORB, SIFT, AKAZE + RANSAC) | Fast and robust to large motion, but RANSAC is random (needs a fixed seed to reproduce) and small, blurry, compressed regions often have too few features. |
| Phase correlation | Very fast and exact for pure translation, but does not handle rotation or perspective without extra steps. |
| Dense optical flow | Handles non-rigid motion but warps each pixel independently, which can move content in ways that are hard to justify. |

### 9.2 Frame integration

Combines aligned frames into one image: **mean** (noise falls with the square root of the
number of frames), **median** (robust to a passing object), or **sigma-clipped mean** (per
pixel, frames further than `sigma` standard deviations from the median are ignored, then the
rest averaged). Sigma clipping is standard in astronomical stacking and is recommended by the
SWGIT guidelines; it keeps most of the mean's noise reduction while rejecting outliers.

### 9.3 Pick frame

Takes one frame out of a range, for example after stabilisation. Exact copy.

### 9.4 Multi-frame super resolution

Builds one higher-resolution image (2×, 3× or 4×) from several frames that sample the scene
at different sub-pixel offsets (a slowly moving car, a hand-held camera).

1. **Register** every frame to the reference with ECC (affine by default, up to 300
   iterations, epsilon 10⁻⁷), optionally on a region. Frames that cannot be registered are
   dropped, because they would only add blur.
2. **Shift-and-add start**: each frame is warped onto the fine grid (bicubic) and the frames
   are combined by median (robust) or mean.
3. **Iterative back-projection** (Irani and Peleg 1991): the current estimate is blurred by a
   Gaussian camera PSF (default sigma 0.8 low-resolution pixels), sampled back into each
   frame's geometry, compared with that frame, and the errors are mapped back to the fine grid,
   combined (median when robust, Farsiu et al. 2004) and added with a step size. 15 iterations
   by default.

*Why this method:* it is model-based. The result is the image that, blurred and sampled like
the camera did, agrees with every observed frame. It cannot add detail that is in none of the
frames, and the median makes one bad frame harmless. *Alternatives:* full Farsiu
bilateral-total-variation regularisation gives slightly cleaner edges but adds a regulariser
that shapes the result; learned video super resolution (BasicVSR, EDVR, VRT) is much more
impressive on benchmarks and generative, so it would be walled off like single-image AI super
resolution and is not used.

### 9.5 Video denoise (motion-compensated)

Denoises every frame of a range using its neighbours, after following the motion between them
(after Liu and Freeman 2010):

1. For each frame i and each neighbour j within the window (default 5 frames, so two each side),
   dense optical flow from i to j is computed with **DIS** (Kroeger et al. 2016, OpenCV's medium
   preset) on lightly blurred 8-bit grey frames.
2. Frame j is warped onto frame i along the flow (bicubic).
3. Each warped neighbour gets a per-pixel weight `exp(−(d / tolerance)²)`, where d is the colour
   difference between lightly blurred versions of frame i and the warped frame j (default
   tolerance 0.06). Where the flow failed (things appearing, disappearing or moving too fast), d
   is large and the neighbour is left out, so moving objects do not leave trails.
4. Frame i and its weighted neighbours are averaged, then light non-local means (strength 4) cleans
   what is left.

Frames are processed in parallel; each output frame depends only on the input frames, so the
result does not depend on the order. Frames at the ends of the range have fewer neighbours.

*Why:* averaging the same scene point over k frames cuts random noise by up to √k without the
loss of detail of single-image denoising, and unlike integration (9.2) it works on moving scenes
and keeps a frame per input frame. *Why DIS:* it is fast enough to run for every pair of frames,
deterministic, and in OpenCV. *Alternatives:* VBM4D and VBM3D give slightly better results but
are slow and have no licence-clean implementation in the bundle; Farnebäck flow is slower and
less accurate on large motion; learned video denoisers (FastDVDnet, VRT) are trained on synthetic
Gaussian noise rather than CCTV compression noise and can invent texture.

---

## 10. AI-assisted steps

All learned models are listed in `forensic/models/manifest.json` with the SHA-256 of their
weights, source, licence, training data and limits. Weights are verified before every load;
a mismatched file is refused. Inference runs on ONNX Runtime: on the graphics card (DirectML on
Windows, CUDA where installed) when a probe shows it reproduces the model's output exactly,
otherwise on every CPU core; one inference runs at a time, and the device used is printed in the
report (section 21). See also [ai-models.md](ai-models.md).

### 10.1 AI super resolution (single image) — generative

Enlarges one image 2×, 3× or 4× with **FSRCNN** (Dong et al. 2016) or **ESPCN** (Shi et al.
2016). The network runs on the brightness channel (Y of YCrCb); colour is enlarged bicubically,
as in the original papers. Large images are processed in 384-pixel tiles with a 16-pixel margin,
wider than either network's receptive field, so tiling does not change the result. The output
is limited to 8192 pixels per side.

*Why these models:* they are small (35 to 100 KB), run quickly and deterministically on a CPU,
are well documented, and carry the Apache-2.0 licence. They invent less than the larger networks
(10.2), so they remain the milder choice. Even the small models predict detail, so the step is
**generative**:

- the result is watermarked "ILLUSTRATIVE ONLY" wherever it is stored, exported or printed,
  and the viewer shows the same banner;
- measurements on a chain containing it are refused;
- it cannot be accepted or exported until an examiner writes a justification of at least
  20 characters, which is logged and printed in the report; agents cannot write it;
- the reviewer agent flags it in every review.

For evidential enlargement use multi-frame super resolution (9.4).

### 10.2 AI enhance and enlarge (Real-ESRGAN) — generative

Enlarges a colour image 4× with **Real-ESRGAN** (Wang, Xie, Dong and Shan 2021), and reduces the
result by area averaging when a scale of 1, 2 or 3 is chosen (scale 1 only cleans the image). Two
networks are bundled: "full" is RRDBNet, the ESRGAN generator (23 residual-in-residual dense blocks,
16.7 million parameters); "compact" is SRVGGNetCompact (1.2 million parameters, about ten times
faster). The image is processed in 192-pixel tiles with a 24-pixel overlapping margin that is cut
away again; the tile grid depends only on the image size, never on the device or thread count.
The 4× result is limited to 8192 pixels per side, so the image must be cropped first.

*Why it was added despite the risk:* FSRCNN and ESPCN were trained on clean images reduced by
bicubic down-sampling, which is not how CCTV degrades, so on real stills they mostly enlarge the
compression blocks and noise. Real-ESRGAN was trained on photographs degraded on the fly by a
second-order model of real cameras (blur, resizing, sensor noise, JPEG), so it removes those
artefacts and gives a far clearer illustration, which examiners asked for. It is also trained
adversarially to produce natural texture, so it invents more: characters, faces and edges in its
output may be plausible and wrong. It is therefore a **generative** step with every control of
10.1 (watermark, no measurement, logged justification, reviewer flag), its description says not
to read characters or faces from it, and multi-frame super resolution stays the evidential
method. *Why Real-ESRGAN rather than SwinIR, HAT or diffusion upscalers:* its weights carry the
BSD-3-Clause licence and convert to ONNX unchanged; SwinIR and HAT were trained on bicubic
degradation like FSRCNN (their real-world variants use the same kind of degradation model as
Real-ESRGAN, with heavier networks), and
diffusion upscalers are much slower and sample random noise, so two runs differ. The weights were
converted from the authors' PyTorch checkpoints by `tools/convert_realesrgan.py`, which pins the
source file hashes, reads the file without PyTorch, refuses anything in it other than tensors,
and copies the weights unchanged.

### 10.3 Face redaction (YuNet)

Finds faces with **YuNet** (Wu, Peng and Yu 2023) through OpenCV's wrapper (score threshold
0.6, non-maximum suppression 0.3) and pixelates, blurs or blanks each box plus a margin, for
disclosure copies. Missed faces can be added as manual regions.

*Why YuNet:* about 75 000 parameters, MIT licence, fast on a CPU, and accurate enough on
frontal and moderately turned faces. *Alternatives:* Haar cascades (Viola-Jones) are free and
tiny but miss far more faces; RetinaFace and SCRFD are more accurate on small faces, but the
widely distributed weights (InsightFace) are licensed for non-commercial research only.
Redaction is not generative (it removes information), so it needs no justification, but the
app reminds the examiner to check every frame before release.

---

## 11. Authentication: file structure and metadata

`forensic/analysis/metadata.py` and `forensic/analysis/jpeg.py`.

### 11.1 Still images

- **EXIF, GPS, XMP**: read with Pillow from all IFDs (main, Exif, GPS, Interop, thumbnail);
  GPS converted to decimal degrees. Binary blobs are summarised, and all text read from the
  file is presented as the file's own content (never interpreted).
- **Consistency checks** that raise a warning: no EXIF at all; a Software tag naming an editor
  (Photoshop, GIMP, Lightroom, Snapseed, PicsArt, Affinity, Paint); modification time different
  from capture time; EXIF dimensions different from the image; XMP editing history; an embedded
  thumbnail whose aspect ratio differs from the image by more than 2 % (a sign of cropping
  after capture) or that cannot be decoded; irregular JPEG structure; bytes after the
  end-of-image marker.
- **JPEG marker walk**: the file is parsed as untrusted input; every segment length is bounds
  checked and the walk stops at the first inconsistency rather than guessing. It lists every
  marker with its offset, reads the quantisation tables (DQT) in natural order, the frame
  header (size, components, chroma subsampling) and comments.
- **Quantisation table match**: the luminance and chrominance tables are compared with the
  libjpeg (IJG) scaling of the ITU-T T.81 Annex K tables at every quality from 1 to 100. An
  exact match says "consistent with a libjpeg-family encoder at quality N", common in software
  and apps; no exact match points to camera firmware or other software. The closest quality and
  the mean difference are reported.

*Why rule-based checks:* each warning is a specific, checkable inconsistency that an
examiner can explain in a sentence, which is what SWGDE's image authentication guideline asks
for.

- **Quantisation tables vs camera database** (`forensic/analysis/qtdb.py`, `forensic/qtables.py`):
  the file's luminance and chrominance tables (the ones the frame's components actually use) are
  looked up, exactly, in an offline database with three layers. *Built in*: tables recorded from
  camera originals in two freely licensed collections, the digicam corpus (CC0, every quality
  setting of each camera) and the metadata-extractor sample images ("free to use however you
  wish"); `tools/build_qtable_db.py` rebuilds it from pinned commits, reading only file headers
  and keeping only the tables and the EXIF Make, Model and Software fields (282 camera models,
  405 table sets). *Generated*: libjpeg at qualities 1-100, with and without chroma tables.
  *Lab*: `python -m forensic.qtables add <folder> --source "<name>"` records the tables of a
  lab's own reference images into the data folder, so the database grows with casework.
  The result lists every camera model and program known to write exactly these tables, the
  nearest camera tables when none match, and, when EXIF names a camera the database knows,
  whether the tables are among that camera's. A mismatch raises `qt.model_mismatch` (yellow in
  triage): consistent with re-saving, unless the camera used a quality setting the database lacks
  (Farid 2006; Kee, Johnson and Farid 2011). Commercial tools ship far larger databases (Amped
  quotes 14,000+ tables); no openly licensed collection of that size exists, which is why the lab
  layer exists.
  *Measured* (see the validation README): 98 % of re-saved images were caught, but 25 % of
  genuine originals held out from the database gave a false mismatch, because the database
  lacked that camera's quality setting. That is why the finding is yellow, not red, and why
  adding the lab's own reference images matters.

### 11.2 Video

Container and stream data from ffprobe, the per-frame I/P/B sequence, GOP lengths, encoder
tags and the field order. Warnings for timestamp gaps larger than 1.9 times the typical frame
interval and for timestamps that do not increase; information for irregular GOP lengths and
interlacing.

---

## 12. Authentication: compression, copy-move, noise and geometric analyses

### 12.1 Error Level Analysis (ELA) — `forensic/analysis/compression.py`

Re-saves the image as JPEG at a known quality (default 90, baseline, 4:4:4, libjpeg standard
tables), takes the absolute difference with the original and amplifies it (default ×20). It
also measures the error per 8×8 block and reports the share of blocks more than 6 robust
deviations from the median.

*Why included, and its limits:* ELA (Krawetz 2007) is widely known and quick, so examiners
expect it. It is strongly content-dependent (edges and texture are bright in authentic
images too) and its reading guide says so. It is never used by triage; the double-JPEG
analyses below are the statistically grounded versions of the same idea.

### 12.2 JPEG Ghost

Re-saves the image at a range of qualities (default 50 to 95 in steps of 5), computes the
squared difference averaged over 16×16 blocks at each, and shows a montage of normalised maps.
A region that was once compressed at a lower quality than the rest shows a dark "ghost" at
that quality (Farid 2009). Local minima of the global difference curve suggest earlier save
qualities.

### 12.3 Aligned double JPEG (A-DJPG) — `forensic/analysis/double_jpeg.py`

When a JPEG is decoded and saved again on the same 8×8 grid, each DCT coefficient's
histogram carries a periodic pattern left by the first quantisation step. The method follows
Bianchi and Piva (2012), with ideas from Lin et al. (2009):

1. Read the decoded luma plane directly in YCbCr (no colour conversion, which would blur the
   trace) and take the 8×8 DCT on the JPEG grid, divided by the file's own quantisation table.
2. Take the same DCT on a grid shifted by (4, 4). Off-grid coefficients carry no quantisation
   trace, so their histogram serves as the model of a **singly** compressed image.
3. For each of the first 15 AC frequencies in zig-zag order, fit a mixture: a share alpha of
   coefficients follows the double-compression model for a first step q1 (1 to 40), the rest
   the single model. The fit maximises the likelihood over q1 and alpha.
4. A frequency "supports" double compression when alpha ≥ 0.3 and the log-likelihood gain is
   above 0.002 per coefficient. The global score is the sum of gain × alpha over supporting
   frequencies; **detection at 0.05** with at least two supporting frequencies.
5. The first quality is estimated as the libjpeg quality whose table best matches the fitted
   q1 values (needs three supporting frequencies).
6. **Localisation**: for every 8×8 block, the log-likelihood ratios of its coefficients under the
   two models are summed over supporting frequencies, smoothed over 3×3 blocks and turned into
   a probability of single compression. In a re-saved image, a pasted region usually lacks the
   trace and is bright in the map. A warning is raised when 1 % to 40 % of blocks exceed 0.8.

*Why this method:* it gives a global test, a first-quality estimate and a per-block map from
one statistical model, its assumptions are stated (aligned grid, first quality lower than the
second), and its accuracy is measured on the validation corpus (section 20). It fails when
the first quality was higher than the second, and after resizing or off-grid cropping, for
which the next analysis exists.

### 12.4 Non-aligned JPEG grid (NA-DJPG)

When a JPEG is cropped, or a region pasted off-grid, and saved again, the first compression's
8×8 grid survives at an offset from the final grid.

1. Take the 8×8 DCT at all 64 grid offsets and measure, per block, the mean absolute value
   of mid and high frequencies (u + v ≥ 4). A grid on which the image was once quantised
   pushes many of those coefficients to zero, so its energy dips.
2. Offsets in the same row or column as the final grid dip in authentic images too. An
   additive row-plus-column model of log energy (median polish, ignoring the final grid at
   (0, 0)) is removed, so a genuine first-compression grid stands out as an isolated dip.
3. The dip's robust z-score is compared with a threshold of 10 for off-axis offsets and 30 for
   on-axis ones (calibrated on the validation corpus); a score of 1 or more means detected.
4. The same test in sliding windows (default 96 pixels) gives a map, so a secondary grid
   confined to one region can be seen.

*References:* Luo et al. (2007) for blocking-artefact grids, Bianchi and Piva (2012) for
non-aligned double compression. *Why this formulation:* it needs no training, its decision
statistic is a single, explainable number, and the median polish removes the main source of
false alarms in simpler blockiness measures.

**Learned alternatives to 12.1 to 12.4.** Splicebuster, Noiseprint, ManTra-Net, CAT-Net and
TruFor localise manipulations across many kinds of edit, often better than the classical
methods on benchmarks. They were not bundled because the published code and weights reviewed
carry research-only or non-commercial licences, and their training data and failure modes are
harder to put in front of a court. A lab that licenses one can install it in the learned
detector slot (section 14.3).

### 12.5 Clone (copy-move) detection — `forensic/analysis/clone.py`

Looks for an area copied to another place in the same image. Images larger than 2048 pixels on a
side are analysed at that size, and results are reported in original pixels. Two detectors run
by default, because each fails where the other works:

- **Keypoints** (Amerini et al. 2011). Up to 20 000 SIFT keypoints are matched against the image
  itself with the generalised 2-nearest-neighbour test (a match is kept while its distance is
  under 0.5 times the next one), ignoring pairs closer than the minimum distance (default 40
  pixels). Affine transforms are then found one at a time by RANSAC (3-pixel threshold), removing
  each one's inliers; a transform needs 8 matches by default and a plausible scale (area ratio
  between 0.25 and 4). Each transform is checked densely: a pixel belongs to the copy where the
  image and its transformed self correlate above 0.85 (local zero-mean normalised correlation in
  7×7 windows) and there is some texture. This finds copies that were rotated or rescaled.
- **Blocks** (Fridrich, Soukal and Lukáš 2003). Every 16×16 block (on a 2-pixel grid) is described
  by its 16 lowest-frequency DCT coefficients; near-flat blocks are skipped because they all look
  alike. The blocks are sorted by coarsely quantised features so similar blocks sit next to each
  other, each is compared with its next eight neighbours, and matching pairs vote for their
  offset. An offset with at least 60 votes is a copy, outlined by the same dense check. This finds
  plain (moved, not rotated) copies in smoother areas where SIFT finds no keypoints.

Each copy is drawn on the map (one side in strong colour, the other in light colour, with lines
joining matching points) and listed with its rotation, scale and shift. A copy raises the warning
`clone.match`, which the Smart Report counts as red.

*Why these two:* the comparative evaluation of Christlein et al. (2012) found that keypoint
methods cope well with rotation, scaling and large images but miss copies in flat areas, where
block methods still find them; using one of each covers both cases. Both are deterministic:
OpenCV's RANSAC seeds its random generator the same way on every call, and the block search is
exhaustive. *Alternatives:* rotation-invariant block features (Zernike moments) did well in that
evaluation but are much slower, and SIFT already covers rotated copies here; PatchMatch-based dense matching (Cozzolino et al. 2015) is more accurate but
considerably more complex to explain and verify; learned detectors (BusterNet) carry
research-only terms. Validated on six real photographs with seeded copies: true positive rate
0.7 for moved copies and 0.5 for rotated and rescaled ones, with no false positives on the
untouched or re-saved images ([validation/README.md](validation/README.md)). Repeated patterns
(tiles, windows, fences, text) match naturally, which the reading guide says.

### 12.6 Noise level map — `forensic/analysis/noise.py`

Measures the strength of the sensor noise in overlapping windows (32 pixels by default, a quarter
window apart) and maps how it differs from the noise expected at that brightness.

1. **Noise in a window**: the principal-component estimate (as in Pyatykh, Hesser and Zheng
   2013). The covariance of all 5×5 patches in the window is built from box sums of pixel
   products, so the cost does not grow with the window size. Image structure concentrates in the
   largest eigenvalues; the noise variance is the mean of the smallest fifth.
2. **Reliability**: the most textured fifth of windows (by largest eigenvalue) and windows that
   are nearly black or nearly saturated are marked unreliable and hatched on the map.
3. **Expected noise**: sensor noise grows with signal and is reshaped by the tone curve, so the
   image's own noise level function is estimated: the median noise of reliable windows in six
   brightness bands, interpolated. Each window is compared with that, not with the whole image.
4. **Regions**: connected groups of reliable windows (at least 12 by default) whose noise is below
   0.2× or above 8× the expected level are outlined.

The thresholds are wide because natural noise varies a lot with focus, texture and JPEG. On six
real photographs, smoothing was found in 70% of cases, but untouched images gave an outline 17% of
the time and re-saved ones 67%. The map is therefore a visual aid: its outlines are information,
not warnings, and it is not in the Smart Report.

*Why the PCA estimate:* it separates noise from texture better than the median absolute deviation
of a wavelet band (Donoho and Johnstone 1994), which counts fine texture as noise, and it is
deterministic and closed-form. *Alternatives:* Mahdian and Saic (2009) segment by wavelet-band noise
and are the classic reference for the idea; learned noise residuals (Noiseprint) are far more
sensitive but carry non-commercial terms.

### 12.7 JPEG dimples — `forensic/analysis/dimples.py`

Agarwal and Farid (2017) found that many cameras' fixed-point DCT rounds with a small constant
bias; summed over the 64 frequencies, the bias lands on one pixel of every 8×8 block, leaving a
faint bump or dip (a "dimple") there throughout the image. libjpeg and most software leave none.

1. **Residual**: luma read straight from the file's YCbCr, minus its 3×3 mean.
2. **Grid table**: the residual averaged at each of the 64 positions in the 8×8 grid over all
   blocks. JPEG blocking raises whole rows and columns (block borders), so an additive row +
   column model is removed by median polish.
3. **Score**: the largest remaining cell as a robust z against the other 63 (spread floored at
   0.02 grey levels). A dimple at **z ≥ 13**. Its position shows the grid offset, so a crop off the
   8×8 grid keeps its dimple at a shifted position.
4. **Map** (only when the image has a dimple): per block, the dimple cell minus the block's other
   cells, averaged over the textured blocks of 64-pixel windows and divided by the image-wide
   value. Blocks quantised to little more than their DC (fewer than 3 non-zero low-frequency AC
   coefficients around them) are skipped and hatched: with nothing to quantise they carry no
   dimple in authentic images either. Blocks below a quarter of the image's strength, in a
   connected group of at least 3 % of the image, lack the dimple; a lacking area of 4-40 % raises
   `dimples.local` (yellow in triage, given its false-alarm rate in the card).

On real camera originals dimples often survive re-saving by software (measured in the card), so
presence shows the image passed through such an encoder, not that the file is the original. The
local map is the main use: a pasted, painted or resampled area does not carry the dimple.
*Measured*: on synthetic cases a dimple was found in 65-100 % of images depending on its
strength, with no false detections; a missing-dimple area was found 45 % of the time with 10 %
false alarms. Of 56 real camera originals only 11 % had a dimple, and 9 % still did after
re-saving at quality 90, so absence means nothing and presence does not show an original.

### 12.8 Luminance gradient (LGA) — `forensic/analysis/gradient.py`

Sobel gradient of the luma after light Gaussian smoothing (1.5 px by default). Hue is the
direction of increasing brightness (red right, round the wheel anticlockwise), brightness the
strength scaled to the image's 99th percentile; a legend wheel is drawn in the corner. Shading
in a real scene follows the light, so a pasted or repainted object often shows directions that
do not fit (Krawetz 2007; Johnson and Farid 2005). A visual aid with no automatic decision and so
no detector card, like ELA's raw map.

### 12.9 PRNU tampering map — `forensic/prnu.py` (`tamper_map`), `forensic/analysis/camera.py`

For an image from a camera whose reference fingerprint K is in the case (Chen, Fridrich, Goljan
and Lukáš 2008):

1. Register the image to K with the PRNU match (rotation, crop offset).
2. In 128-px windows (16 px apart) measure the normalised correlation ρ between the noise
   residual W and I·K.
3. **Predict** ρ for each window from its content (brightness, brightness², texture, texture ×
   brightness, saturation) by least squares on the image's own windows, refitting six times
   without windows far below the fit, so tampered windows do not shape the predictor.
4. **No-fingerprint spread** σ0: the same windows against K shifted by half a frame.
5. A window is **missing the fingerprint** when ρ is more than 3 prediction errors below its
   prediction and within 3 σ0 of zero, and only where the prediction is high enough for that to
   be decidable (else hatched). Isolated windows are dropped; the outlined area is the union of
   the failing windows. Only shown when the whole image matches (PCE ≥ 60).

*Measured*: areas pasted from another camera were found 65 % of the time and areas copied from
elsewhere in the same image 83 %, with no false outlines on untouched images. *Why this
approach:* predicting the expected correlation from content, rather than using one fixed
threshold, keeps dark, flat and saturated areas, where the fingerprint is always weak, from
being outlined as tampered.

### 12.10 Fusion map — `forensic/analysis/fusion.py`

Dempster-Shafer fusion of the local analyses (after Fontani, Bianchi, De Rosa, Piva and Barni
2013). Each source gives a per-pixel strength of tamper evidence s in [0, 1]: A-DJPG (how much
less double-compressed a block looks than the image's typical block, a robust z of its
log-likelihood ratio from 2 to 6), NA-DJPG (local grid score), dimples (1 − local strength) and
noise (|log ratio to the expected noise| beyond 2×). Each counts only when its condition holds
(A-DJPG: the file is double compressed; NA-DJPG: no secondary grid over the whole image;
dimples: the image has one), and none speaks in flat blocks, where all of them err. Its belief
assignment is r·s for "tampered", r·(1 − s)/2 for "authentic", the rest uncommitted, with fixed
reliabilities r (A-DJPG 0.6, dimples 0.6, NA-DJPG 0.45, noise 0.3); Dempster's rule combines
them pixel by pixel. Areas of belief ≥ 0.55 and at least 1 % of the image are outlined, with the
analyses that support each. Only A-DJPG and dimples can pass that alone, and only with strong
evidence. Amped's Fusion Map is labelled AI-based; this one is a fixed classical rule, so it is
reproducible and every contribution is listed.
*Measured*: 78-88 % of pasted areas were found depending on which traces they left; false
outlines on 0 % of single-saved images, 5 % of double-saved ones and 0 % of re-saved camera
originals with dimples.

### 12.11 Geometric consistency: shadows, reflections, perspective — `forensic/analysis/geometry.py`

Three checks of the scene's geometry, after Kee, O'Brien and Farid (shadows, ACM TOG 2013) and
O'Brien and Farid (reflections, ACM TOG 2012). The examiner clicks pairs of points:

- **Shadows**: a point on a cast shadow, then the point on the object that casts it. The line
  from shadow to object passes through the projection of the light in the image plane.
- **Reflections**: a point on an object, then the same point in its reflection in one flat
  surface. All such lines meet at the vanishing point of the mirror's normal.
- **Perspective**: two points along each of several lines that are parallel in the scene. They
  meet at one vanishing point.

Each pair becomes a wedge with its apex on the first point (the line's midpoint for
perspective), opening around the clicked direction by a half-angle = tolerance (default 2°, for
pairing and model error) + atan(2 x click error / segment length) (default click error 2 px, so
short constraints widen more). Shadow and reflection wedges are one-sided, and are also tried all
reversed (a light behind the camera projects on the other side of every shadow); perspective
wedges are two-sided because the clicked order of a line's points is arbitrary.

The constraints are consistent when one point lies in every wedge. The intersection of wedges is
a union of convex polygons whose vertices are intersections of wedge boundary lines, so the test
is exact: every pairwise intersection (and the corners of a box 200 image diagonals wide, which
stands in for points at infinity) is checked against every wedge. When none fits, the smallest
conflicting set is found by exhaustive search over subsets of 2 to 6 constraints (Helly's
theorem bounds a conflict of convex wedges at three for one orientation). A bisection then
reports the tolerance up to which the conflict persists (or, when consistent, the tightest
tolerance that still fits, and the best-fit light or vanishing point at that tolerance), which is
what an examiner reports instead of a yes/no at one arbitrary tolerance. The map draws the wedges
(conflicting set in red), the feasible region in green and the best-fit point or an arrow
toward it.

*Why this way:* it is the published, peer-reviewed method Amped Authenticate also implements,
it needs no training data, and its result is a geometric fact the examiner can demonstrate.
*Known limits:* a consistent result does not show the image is authentic; mis-paired points,
extended or multiple lights, non-planar mirrors and lens distortion produce false conflicts.
Measured on seeded synthetic constraint sets (detector cards): no false conflicts with 1 to 2 px
click error, and a constraint turned by 20° is found in 84 to 88 % of sets (over 90 % with five
or more constraints, under 15 % when turned by only 5°).

---

## 13. Camera identification (PRNU)

`forensic/prnu.py` and `forensic/analysis/camera.py`. Every sensor has a faint, fixed,
multiplicative noise pattern K (photo-response non-uniformity): pixel i records
`I = I0 × (1 + K) + noise`. The implementation follows the Binghamton reference
(Lukáš, Fridrich and Goljan 2006; Goljan, Fridrich and Filler 2009).

**Noise residual.** Each colour channel (0 to 255) is denoised with the **Mihçak wavelet
denoiser**: a 4-level Daubechies-8 wavelet transform; in each detail band the local signal
variance is estimated in 3, 5, 7 and 9-pixel windows, the minimum is taken, and the
coefficients are Wiener-shrunk assuming noise sigma 3. The residual is the part the denoiser
removes. The three channel residuals are combined into luma, and **zero-mean total** removes
row and column means on each of the four 2×2 colour-filter sub-lattices (which hold
demosaicing artefacts common to all cameras of a model).

**Fingerprint.** From N images of the camera, `K = Σ(W × I) / Σ(I²)`, the maximum-likelihood
estimate, excluding saturated pixels (above 250). The estimate is zero-meaned again and
**Wiener-filtered in the DFT domain** to suppress periodic artefacts (JPEG blocking, CFA
interpolation) that are shared by other cameras. At least two images are required; 20 or more
flat, bright, unsaturated images are recommended.

**Matching.** The questioned image's residual times its intensity is cross-correlated with the
fingerprint by FFT. The score is the **peak-to-correlation energy (PCE)**: the squared peak
divided by the mean squared correlation outside an 11×11 neighbourhood of the peak. The search
covers the four 90-degree rotations, every crop position (when the image is smaller than the
fingerprint) and, optionally, down-scaling from 100 % to 50 % in 5 % steps. **Decision at
PCE 60**, the threshold from Goljan, Fridrich and Filler's large-scale test (about 1 false
alarm in 100 000 for full-size images). The number of hypotheses tried is reported, because
searching more positions makes chance matches more likely.

*Why this method:* it is the most validated camera-identification method in the literature,
has been accepted as evidence in courts, with a decision threshold from a test on over a million
images. *Alternatives:* learned camera-model classifiers identify the model, not the individual
device, and carry the usual training-data questions; Noiseprint is model-level and
non-commercially licensed. *Known limits* (printed in the reading guide): strong compression,
resizing and heavy processing weaken the fingerprint, and modern phones' computational
photography can weaken or fake a match, so validate on the same phone model.

---

## 14. Synthetic media: provenance, camera traces, learned detectors

`forensic/analysis/synthetic.py`.

### 14.1 Content credentials and AI provenance

- **C2PA manifests** (Content Credentials) are read and validated with the reference `c2pa`
  library, **offline**: no certificate revocation (OCSP) or remote manifest fetching. The
  validation checks that the signed hashes match the content and that the claims are intact.
  Signers are "trusted" only if the lab configures a trust list
  (`FORENSIC_C2PA_TRUST_ANCHORS`); otherwise a valid signature is reported as from an untrusted
  signer.
- **Declarations of AI generation**: the IPTC digital source type in C2PA actions and in XMP
  (`trainedAlgorithmicMedia`, `compositeWithTrainedAlgorithmicMedia` and others); PNG text
  chunks of the kind image generators write (`parameters`, `prompt`, `workflow` and others);
  names of generators in metadata fields (DALL-E, Midjourney, Stable Diffusion, Firefly, Imagen,
  Gemini, FLUX, Sora, Runway and others).

*Why:* a signed provenance record is the only way to *positively* establish where a file came
from, and an explicit AI-generation declaration is strong evidence. The absence of either means
nothing (most cameras write no credentials and platforms strip metadata); the reading guide
says so.

### 14.2 Camera-pipeline traces (CFA and resampling)

**CFA demosaicing traces.** A camera measures one colour per pixel through a Bayer filter and
interpolates the rest. In the green channel, half the pixels are measured and half
interpolated, so the interpolated half fits its four neighbours far better. The code predicts
each green value from its four neighbours, and in 32-pixel blocks compares the prediction
error on the two quincunx lattices as a log ratio (after Gallagher and Chen 2008, and Ferrara
et al. 2012 for the block map). The flattest quarter of blocks is ignored. Traces are
**present** when the median log ratio is at least 0.15 in magnitude and at least 75 % of blocks
agree in sign. A block map shows where the pattern is present or reversed.

**Resampling.** Scaling or rotating after capture makes neighbouring pixels periodically
correlated. Following Kirchner (2008), a fixed linear predictor is applied to the luma, its
residue is turned into a "p-map", and the p-map's spectrum is searched for peaks relative to a
median-filtered background (detection at 9 times background). For JPEG files, peaks on the
8-pixel grid frequencies are ignored because compression causes them. The centre 1024×1024 is
analysed on large images (periodicity is global).

*Why Kirchner's fixed predictor rather than Popescu and Farid's EM method:* the same detection
power on typical factors, without an iterative estimation whose result depends on
initialisation, and an order of magnitude faster.

*Limits:* both traces disappear after JPEG at quality 95 or below, after resizing, and in many
phone pipelines; the validation card gives the measured fall-off.

### 14.3 Generated-image detector (GAN and diffusion) — `forensic/analysis/generated.py`

A learned detector ships: Community Forensics (Park and Owens, CVPR 2025), a ViT-Small/16 at
384 x 384 trained on 2.7 million images from about 4,800 generators (mostly latent-diffusion
models and fine-tunes, plus GANs, pixel-diffusion and commercial models) and as many real
photographs. Its weights are MIT-licensed, so they ship in the offline installer. The published
safetensors file was converted to ONNX by `backend/tools/convert_commfor.py` without PyTorch
(weights copied unchanged); the converted model reproduces the authors' published scores on
their example images to within 4e-6.

Inference follows the authors' evaluation protocol exactly: shorter side resized to 440 with
bilinear filtering, centre crop 384, ImageNet normalisation, sigmoid of one logit. A score of
0.5 or more is reported as consistent with a generated image, and 0.2 to 0.8 as uncertain
(Amped uses a similar uncertain band). The mirrored image is scored too, and a difference over
0.3 is flagged as an unstable score.

*Measured* on a 4,769-image sample of the authors' evaluation set (20 generators held out from
training): 84 % of generated images caught at 0.4 % false alarms (AUC 0.98); 72 % after JPEG 90,
64 % after JPEG 75 and 73 % at half size, with false alarms staying under 1 %. By generator:
94-100 % for open diffusion models, GANs and Midjourney 5.2; 76-89 % for DALL-E 2/3, Imagen 3 and
Ideogram 1; only 35-65 % for Adobe Firefly 2/3, Midjourney 6.1, Ideogram 2 and Hourglass. Full
figures are in the validation README and the detector card.

*Why this model:* among the detectors with open weights it was trained on by far the most
generators, it is the only strong one whose weights carry a permissive licence (Ojha et al.
2023, Cozzolino et al. 2024, NPR and the GRIP/PoliMi models are non-commercial, unlicensed or
GPL), and its authors publish an evaluation on generators held out from training. *Known
limits:* it scores whole images, so a generated object pasted into a real photo is usually
missed; generators released after late 2024 are not in its training data; heavy processing
moves scores both ways.

### 14.4 Learned AI-image detector (lab-installed slot)

A lab can install its own ONNX detector with a model card (training data, training date,
version, input preprocessing, output activation, threshold and validation), for example one
trained on newer generators. The analysis runs it in centre-crop, resize or tile mode (up to 36
tiles, mapped), and reports the score, the threshold, the model's identity and weights hash,
and its training date. Detectors age quickly as generators change; a lab-licensed, lab-validated
model keeps that responsibility and the evidence trail clear.

---

## 15. Face-swap and face-edit checks

`forensic/analysis/faces.py`. A face swap or face edit pastes a face rendered by another
process into a host image. The pasted region typically differs from its surroundings in
sensor-noise level and fineness of detail, and in a re-saved JPEG it often lacks the image's
double-compression history.

1. **Find faces** with YuNet (score threshold 0.6) and/or regions the examiner marks.
2. **Measure** inside an ellipse at 0.8 of the face box and in a ring from 1.25 to 1.65 times
   the box:
   - *noise* by Immerkær's fast estimator (absolute response to a 3×3 Laplacian-difference
     kernel), taken from the flattest 60 % of pixels by gradient so texture does not inflate it;
   - *detail* as the mean absolute Laplacian (after a 0.8-pixel Gaussian), divided by the noise
     so a noisy region is not mistaken for a sharp one.
   The face is described by two log ratios, inside versus ring.
3. **Compare with the image itself**: the same measurement is taken at 200 random places of the
   same size (seeded, avoiding faces), and each log ratio becomes a robust z-score (median and
   MAD of those 200). A z of 4 or more is flagged: the face differs from its surroundings more
   than almost any other region of the image does.
4. **Compression history**: if the image passes the A-DJPG test (12.3), the share of the face's
   blocks that look singly compressed is compared with the whole image's. A face with half its
   blocks single-compressed in an image where at most a quarter are is flagged.
5. **Reliability by size**: faces under 12 pixels between the eyes are not assessed; under 40
   are reported as "limited".
6. **Video**: frames are sampled (default 25 frames, every 5th), faces tracked by box overlap
   (IoU ≥ 0.3), and a strong frame-to-frame fluctuation of the noise ratio (standard deviation
   above 0.35 over at least 5 frames) is flagged as consistent with per-frame face rendering.
7. **Score and result**: each face (or video track) gets a score from 0 to 1.0 and a result,
   TRUE (face-swap or face-edit indicated) or FALSE. With z the larger of the two |z|-scores,
   score = z² / (z² + 4²), so z = 0 gives 0, the flagging threshold z = 4 gives exactly 0.50,
   z = 2 gives 0.20 and z = 8 gives 0.80; the score is rounded down so 0.50 never appears below
   the threshold. A face flagged for its compression history scores at least 0.5 + half the
   difference in single-compressed share; a video track flagged for flicker scores at least 0.50.
   The result is TRUE at 0.50 or more. The item's result is that of its highest-scoring face.
   The score measures how unusual the face is within its own image; it is not a probability
   that the face was manipulated.

*References:* Mahdian and Saic (2009) for noise inconsistency, Immerkær (1996) for the noise
estimator, Li et al. (2020, Face X-ray) for the blending boundary idea, Bianchi and Piva (2012)
for the compression history.

*Why a classical, self-calibrating test:* comparing the face with 200 places in the same image
means the image's own variability sets what counts as unusual, which works across cameras and
compression levels without training. *Alternatives:* learned deepfake detectors (XceptionNet
on FaceForensics++, EfficientNet ensembles from the DFDC challenge, newer CLIP-based detectors)
score higher on their benchmarks but generalise poorly to new generators and carry dataset
licence restrictions; one can be installed in the learned slot. *Known limits:* make-up, motion
blur, focus on the face and phone beautification also change noise and detail; modern swaps
can match noise. A small z is not evidence of authenticity.

---

## 16. Video authentication

`forensic/analysis/video.py`.

### 16.1 Double encoding (variation of prediction footprint)

When a video is decoded and re-encoded, frames that were intra-coded (I) in the first encoding
and become predicted (P) in the second are predicted unusually badly from their neighbours, so
the second encoder spends more intra macroblocks and fewer skipped ones on them (Vázquez-Padín
et al. 2012).

1. FFmpeg's `-debug mb_type` output gives each decoded frame's picture type and the count of
   intra and skipped macroblocks (single-threaded decode, up to 3000 frames by default).
2. For P-frames only, the intra share and the negative skip share are each turned into a robust
   z-score against the median of the 6 neighbouring P-frames on each side, and added.
3. P-frames scoring 4 or more (excluding the frame right after an I-frame) are candidate
   footprints. Detection needs at least 3 candidates with a regular spacing (60 % of gaps within
   25 % of the median gap). The median gap estimates the first encoding's GOP length.

Works on H.264 and MPEG-1/2/4 Part 2 streams, for which FFmpeg reports macroblock types. *Why
VPF:* it detects re-encoding and estimates the original GOP from information in the bitstream,
without decoding to pixels and comparing, and it is well cited. *Limits:* it fails with
B-frame-heavy or constant-quality second encodings, very static scenes, and when the second GOP
is a multiple of the first. Re-encoding alone is not manipulation; it says the file is not the
recorder's original stream. HEVC is not yet supported because FFmpeg does not expose its
coding-unit types the same way.

### 16.2 Frame duplication and deletion

1. Every frame is decoded to a 96-pixel-wide greyscale thumbnail (area scaling, which averages
   out compression noise).
2. The frame-to-frame change is the mean absolute difference of consecutive thumbnails.
3. **Repeated frames**: change below 15 % of the median change (and below 0.6 grey levels).
4. **Jumps**: change with a robust z-score of 8 or more against its 8 neighbours on each side,
   and more than twice the median. A jump can be a deletion, an insertion, a cut, a camera
   switch or a light turning on.
5. **Repeated segments**: runs of at least 5 frames that reappear later, compared by RMS
   difference under half the typical change, and only if the run contains motion (a static
   scene repeats trivially). This follows Wang and Farid (2007).
6. **Timestamp gaps**: intervals longer than 1.5 times the median frame interval.

*Why thumbnails and simple differences:* they make the test fast enough to scan tens of
thousands of frames, and each finding points the examiner to specific frames to look at,
rather than producing an opaque score. Optical-flow-based and learned inter-frame forgery
detectors exist; they are more sensitive to single-frame deletions in moving scenes but slower
and harder to explain, and CCTV's own frame drops would still dominate their false alarms.

---

## 17. Measurement: height, distance, speed

`forensic/measure.py`. Every result carries a **95 % interval** from Monte Carlo propagation:
the clicked points are perturbed by Gaussian noise of the stated clicking uncertainty (default
1 pixel), and for plane methods the surveyed coordinates by the stated survey uncertainty; the
measurement is recomputed 2000 times (400 for camera resection, which is slower) and the 2.5th
and 97.5th percentiles are reported. The random generator is seeded, so the interval is
reproduced exactly. If more than half the samples fail, the interval is reported as unknown,
which means the geometry is unstable.

*Why Monte Carlo rather than analytic error propagation:* the measurement functions are
strongly non-linear (vanishing points can move far for a small click change), and first-order
propagation underestimates the interval exactly when it matters. Monte Carlo makes no
linearity assumption and its method is simple to describe.

### 17.1 Height by single-view metrology

From one image and one object of known height standing on the same ground plane (Criminisi,
Reid and Zisserman 2000):

1. The examiner traces at least two lines that are **vertical** in the scene and two pairs of
   lines that are **parallel on the ground** in two directions.
2. Vanishing points are the least-squares intersections of each set (smallest singular vector
   of the stacked line equations), so more lines average out clicking error.
3. The two ground vanishing points define the **vanishing line** (horizon) of the ground plane.
4. For an object with base b and top t, the ratio
   `‖b × t‖ / (|l · b| × ‖v × t‖)` (homogeneous coordinates, l the horizon, v the vertical
   vanishing point) is proportional to its height. The target's height is the reference height
   times the ratio of the two objects' ratios.

*Why:* it needs no camera calibration and no survey, only lines that exist in most scenes and
one known height, and its assumptions are explicit (listed in the app and the report).

### 17.2 Distance and speed on a plane

The examiner clicks at least four points on the ground whose positions were surveyed at the
scene. A **homography** from image to ground is fitted by least squares over all points
(OpenCV `findHomography`, method 0) and two points are mapped onto the ground to measure their
distance. Speed is that distance (the same ground-contact point in two frames) divided by the
time between the frames taken from the video's own timestamps, reported in m/s and km/h. The
maximum residual of the survey points is reported as a fit check.

*Why least squares over RANSAC:* with a handful of carefully surveyed points every point should
be used; a mis-surveyed point shows up in the residual and should be fixed, not silently dropped.

### 17.3 Height by camera resection (photogrammetry)

From at least six points surveyed in 3D:

1. The principal point is assumed at the image centre with square pixels; the focal length is
   unknown. For each candidate focal length, the camera pose is solved by **SQPnP** (a globally
   optimal PnP solver) and refined by Levenberg-Marquardt; the cost is the RMS reprojection
   error.
2. The focal length is scanned at 40 log-spaced values from 0.3 to 20 times the image diagonal,
   then refined by 30 golden-section iterations.
3. The ray through the target's base is intersected with the ground (Z = 0); the target's height
   is where the vertical line through that point comes closest to the ray through the clicked top.
4. A reprojection error more than 3 times the clicking uncertainty raises a warning (mis-clicked
   point, mis-surveyed point or lens distortion).

*Why:* it is the computational form of reverse-projection photogrammetry (ASTM E2825), needs no
second image, and recovers the camera's position and focal length as a check on the survey.
*Alternatives:* a full calibration with distortion would need many more control points than a
typical scene survey provides; a scene reconstruction from multiple views is planned.

---

## 18. Recorder (DVR) exports

`forensic/formats.py`.

**Identification.** The first 64 KB are matched against signatures: Dahua DAV (`DHAV`),
Hikvision (`IMKH` header; older `4HKH` header), HiSilicon (`HXVS` / `HXVT`), Xiongmai
(`00 00 01 FC/FE` key-frame headers with a plausible codec, frame rate and size), MPEG program
and transport streams, raw H.264, H.265, MPEG-4 Part 2 and MPEG-2 elementary streams, AVI,
MP4/MOV, ASF and Matroska. The elementary codec is guessed by counting start codes: VOL and VOP
headers for MPEG-4, sequence and picture headers for MPEG-2 (both checked first, since their
codes have the H.264 forbidden bit set and so never start an H.264 NAL unit), SPS, PPS and slice
NAL units for H.264, VPS, SPS and PPS for H.265, and complete JPEG images (walked marker by
marker) for Motion JPEG.

**Parse (native vendor parsers).** `forensic/dvr.py`. No vendor SDK is used; each layout comes
from a public open-source demuxer:

- *Dahua DAV* (FFmpeg `libavformat/dhav.c`): 24-byte `DHAV` header (frame type, channel, frame
  number, record length, packed date, 16-bit millisecond counter, extension length), extension
  records (0x80/0x82 picture size, 0x81 codec and frame rate), payload, `dhav` trailer. Time is
  the date to the second plus the millisecond counter's steps within it, as FFmpeg does; a step
  back larger than half the counter range is a wrap, a smaller one is reported as an anomaly.
  Records are kept per channel: FFmpeg's demuxer mixes all channels into one stream, Lucida
  extracts the first and lists the others.
- *Xiongmai* (OpenIPC python-dvr): `00 00 01 FC` key frame (codec, frame rate, width/8,
  height/8, packed date, length), `FD` P frame (length), `FE` JPEG frame, `FA` audio and `F9`
  information records. Frames are timed by the frame rate in the latest key-frame header; each
  key frame's recorder date is compared with that and departures over 2 s are listed as clock
  jumps.
- *HiSilicon* (FFmpeg `libavformat/hxvs.c`, VLC `hx.c`): 16-byte `HXVS` (H.264) or `HXVT`
  (H.265) header with the picture size, then `HXVF` records of one NAL unit each with a
  millisecond timestamp and a key flag, `HXAF` audio and an `HXFI` index. NAL units with the
  same timestamp form one frame.
- *MPEG program stream* (ISO/IEC 13818-1), including Hikvision's 40-byte `IMKH` header and its
  private-stream metadata: pack headers (MPEG-1 and MPEG-2), the first video stream's PES
  payloads are joined, split into pictures, and each PTS is given to the first picture that
  begins in its PES packet. Pictures without a PTS are placed evenly between their neighbours
  and counted.
- *MPEG transport stream* (ISO/IEC 13818-1): 188-, 192- (M2TS) or 204-byte packets found by
  sync-byte spacing; PAT and PMT read for the declared stream types; PES reassembled per PID;
  the video PID is the largest one whose payload is recognisably H.264, H.265, MPEG-4 or MPEG-2,
  whatever type the PMT declares (recorders use private types such as 0x06 or 0x80). Frames are
  timed by DTS where present, else PTS. Continuity-counter gaps are counted as lost packets.
- *AVI* (Microsoft RIFF AVI and OpenDML): the first video stream's `strh` gives the frame rate
  (dwRate / dwScale), `strf` the size and FourCC; `NNdc`/`NNdb` chunks of that stream are the
  frames, whatever the FourCC. An empty chunk is a dropped frame and advances the clock, so it
  shows as a gap. Vendor bytes before a frame's first start code are cut and counted.
- *Network captures* (`forensic/dvr_net.py`): pcap (µs and ns) and pcapng (section, interface
  with `if_tsresol`, enhanced and simple packet blocks); Ethernet with VLAN tags, Linux cooked
  v1/v2, raw IP and loopback; IPv4 and IPv6. RTP is taken from UDP and from RTSP connections
  (TCP reassembled by sequence number, then `$`-framed interleaved packets, RFC 2326 10.12).
  RTSP's SDP (`a=rtpmap`) names the payload types where the capture has it; otherwise each RTP
  stream is depacketized as H.264 (RFC 6184: single NAL, STAP-A, FU-A) and H.265 (RFC 7798:
  single NAL, AP, FU) and kept when the result is a valid stream, or read as MPEG-PS when its
  payload starts with a pack header (Hikvision, GB/T 28181). The video stream is the largest
  one that qualifies. Packets are ordered by extended sequence number, duplicates dropped and
  gaps counted as lost; each RTP timestamp (90 kHz, unwrapped) times one picture. The wall
  clock is the capture time of the first packet, so it includes network delay and the capture
  computer's clock error, and the record says so.

The frames are written into MPEG transport stream by Lucida's own writer (PAT, PMT, one PES per
frame with its PTS on a 90 kHz clock, PCR 100 ms ahead), so the bytes are deterministic and
nothing is re-encoded. Motion JPEG has no transport-stream mapping and is stream-copied into
Matroska at the measured rate. The record keeps the timing summary: frame and key-frame count,
median interval, measured and recorded frame rate, recorder clock span and precision, every gap
over 1.5 intervals and every timestamp that went backwards (which is placed one interval after
the previous frame so the copy plays; the original value is listed).

**Remux (stream copy).** Containers FFmpeg can read are copied into MPEG transport stream with
`-c copy` and bit-exact flags: no re-encoding, so every compressed frame is byte-identical to the
recorder's, and the recorder's timestamps are kept. For Hikvision, the 40-byte vendor header is
skipped.

**Carve.** For unknown containers, every start code is found; each unit is kept if it is
syntactically valid (for H.264/H.265 the forbidden bit clear and a type in the valid range; for
MPEG-4 and MPEG-2 a start code value that the standard defines) and cut where a known vendor
marker (`DHAV`, `IMKH`, `HXVS`, `HXVF` and others) begins, so container bytes are not fed to
the decoder. Motion JPEG is carved as complete JPEG images. The result has no timestamps, so
frame n is placed at n / frame rate seconds and the report says so.

**Validation.** There are no vendor recordings in the repository, so `tests/test_dvr_formats.py`
builds files in each vendor layout around real encoded streams (H.264, H.265, MPEG-4, MPEG-2,
Motion JPEG) and checks that the working copy decodes to exactly the same pictures (FFmpeg
per-frame MD5) at the timing written into the container, including gaps, a clock that steps
back, a corrupted record, a second camera channel and interleaved audio. The constructed Dahua
file is also read by FFmpeg's own `dhav` demuxer with the same pictures and times. The
constructed AVI is read by FFmpeg's AVI demuxer when its FourCC is one FFmpeg knows, and the
constructed pcap and pcapng captures are read by Scapy with the same packet times and RTP
fields. The AVI, transport stream and capture tests add dropped frames, an unknown FourCC with
per-frame vendor headers, a private stream type, M2TS packets, lost and reordered packets, RTP
sequence and timestamp wrap, a TCP retransmission and a second RTP stream.

Either way the output is a new evidence item recording the original's hash, the method, the
exact command (with local paths removed) and the FFmpeg version, so a second examiner can repeat
it and get the same bytes.

*Why not transcode:* transcoding (as some players' "export to AVI" does) re-compresses every
frame, destroying detail and the double-encoding evidence; stream copy is lossless. *Why
carving as the fallback rather than vendor SDKs:* SDKs are closed and platform-specific; carving
recovers the video from any container that holds standard H.264/H.265, which covers most
recorders, and is fully described by its rules.

---

## 19. Built-in agents: triage, planner, reviewer

The built-in agents are deterministic programs (rules and measured scores), not language models.
They act only through the same service layer as the examiner, every action is logged with the
agent's name and version, and anything they add to a chain is a *proposal* that stays out of the
findings until an examiner accepts it.

### 19.1 Triage (Smart Report)

`forensic/triage.py` (rules version 1.3.0). A fixed battery per media type: images get file
metadata, provenance, clone detection, and, for JPEGs only, the quantisation-table lookup,
A-DJPG, NA-DJPG and JPEG dimples; videos get metadata, provenance, frame
integrity and double encoding (when the codec is supported). A fixed, versioned table maps each
warning code to **red** (a local or structural inconsistency: a region inconsistent with the
compression history, two near-identical areas (possible copy-move), a thumbnail mismatch, an
irregular JPEG structure, backwards timestamps, an
AI declaration, invalid credentials, a repeated moving segment) or **yellow** (a processing
history that limits what can be said: re-saving, editing software, missing EXIF, timestamp gaps,
re-encoding). The item takes the highest colour.

*Why fixed rules rather than a learned score:* the full rule table is printed in the report, so
anyone can see why an item was sorted where it was. Green means no check in the battery found an
inconsistency; it is not a finding of authenticity.

### 19.2 Enhancement planner

`forensic/agents/planner.py` and `quality.py`. Given a goal in words, it picks a workflow by
keywords (plate or text; low light; stabilise and integrate; general), builds 3 to 8 candidate
chains of classical filters (the low-light workflow includes the illumination-map enhancement of
5.9) (with multi-frame super resolution or integration first when a frame
range is given), previews each on the region of interest and ranks them by a no-reference score:

`score = ln(sharpness ratio) + 0.5 × ln(contrast ratio) − 1.5 × max(0, ln(noise ratio)) − 10 × increase in clipped share`

where sharpness is the **Tenengrad** measure (mean squared Sobel gradient), noise is
**Immerkær's** estimate and contrast the standard deviation of luma. The best two become proposed
chains.

*Why these measures:* they are cheap, deterministic and explainable. The score is a ranking aid
only; no-reference quality metrics reward sharpening and contrast that can be inappropriate, so
the examiner judges the result. Learned quality metrics (BRISQUE, NIQE, MUSIQ) were not used
because they are trained on aesthetic judgements of ordinary photos, not on readability of
evidence.

### 19.3 Reviewer

`forensic/agents/reviewer.py`. Does mechanically what a second examiner would: re-hashes every
original, verifies the audit chain, re-runs every rendered chain **twice** from the originals
with no cache (checking both determinism and the recorded hash), re-runs every analysis and
measurement and compares result hashes, verifies the weights of every model used, and flags
generative steps, unjustified ones and unaccepted agent proposals. It changes nothing except
writing its own logged review, which is printed in the report.

---

## 20. How detector accuracy is measured

`forensic/validation/`. `python -m forensic.validation run` generates a corpus of photo-like
synthetic scenes from fixed seeds (sky gradient, multi-scale textured ground, sharp-edged objects,
optional text, sensor noise), applies each manipulation the detectors target (double compression,
crop between saves, splices, resampling, face-like region edits, video re-encoding and frame
deletion with FFmpeg), runs every detector, and writes a **detector card** per detector: task,
threshold, true and false positive rates, AUC, results by condition and known failure modes. The
app shows each card's headline next to the detector and the report prints it. The latest numbers
are in [validation/README.md](validation/README.md).

Thresholds quoted in this document (A-DJPG 0.05, NA-DJPG 10 and 30, CFA 0.15, resampling 9, face z
4, VPF z 4, frame jumps z 8) were calibrated on this corpus; PRNU's PCE 60 comes from the
published large-scale test.

*Why synthetic first:* it gives exact ground truth and isolates each effect, so a regression in
the code is caught by the test suite (which fails if accuracy drops below the published floor).
It is **not** real-world accuracy. Run with `--pristine <folder of camera JPEGs>` to derive the
same manipulations from real camera images, and validate on public sets (Columbia, CASIA, DSO-1,
Dresden, VISION) and on the lab's own material before relying on a detector in casework.
Clone detection and the noise map have been run this way on six real photographs (the
scikit-image samples), with 60 seeded manipulations per condition; six photographs is a small
corpus, so the lab should repeat it with its own images.

---

## 21. Performance, determinism and the job queue

Speed comes from four places, each chosen so that a result is identical whatever the machine
load, thread count or device (`forensic/compute.py`):

- **All CPU cores, split into independent pieces.** Work is divided only where each piece's
  result cannot depend on which thread computed it or in what order: row blocks of an image (about
  four per thread), colour channels (deconvolution, the FFT notch), frames of a range (single-image
  filters, stabilisation, video denoise, registration in multi-frame super resolution) and box
  sums (the noise map). Per-pixel statistics over frames (median, mean, sigma clipping) are
  computed per row block with the same arithmetic as the whole-image version. OpenCV is allowed
  every core, because its own parallel loops also split by rows; OpenCL stays off, because its
  kernels can differ from the CPU path in the last bit and between drivers. A test runs every
  filter with one thread and with many and requires identical pixel hashes.
- **The graphics card for learned models.** ONNX Runtime uses DirectML on Windows (any DirectX 12
  card, such as the RTX A4000, with the normal driver) or CUDA where installed. Before a model's
  first use, it is run twice on the card on a fixed input; the card is used for that model only if
  both outputs are identical to the bit, otherwise the model runs on all CPU cores. Inference is
  serialised (one at a time per process), which keeps results independent of load and is required
  by DirectML. The self-test and the report's software environment name the device. Note that the
  same model on a GPU and on a CPU need not give the same last bits; a result is reproduced on the
  same device it was made on, and the report records which that was.
- **RAM.** Intermediate chain results (a quarter of memory, at most 32 GB) and decoded video frames
  (an eighth, at most 16 GB) are cached, so changing a late step or stepping through a video does
  not recompute or re-decode the rest (sections 3.2 and 4). Verification and the reviewer always
  bypass both caches.
- **Leaner arithmetic.** Decoding writes straight into the result array and converts 8-bit values
  with a lookup table, avoiding a full temporary copy of every frame.

`threads`, `cache_mb`, `frame_cache_mb` and `ai_device` in `workbench.ini` (or `FORENSIC_THREADS`,
`FORENSIC_CACHE_MB`, `FORENSIC_FRAME_CACHE_MB`, `FORENSIC_AI_DEVICE`) override the defaults.

*Why not simply use multi-threaded libraries as they come:* parallel reductions that add numbers
in an order that depends on scheduling (a parallel sum, some GPU kernels) can change the last bit
from run to run, which would make "reproduced bit for bit" fail for no forensic reason. Splitting
into independent pieces gets almost all of the speed of a many-core workstation without that risk.
*Why the GPU only for models:* the classical filters are memory-bound and gain little from a GPU
once they use every core, while porting them would add a second implementation of each to
validate; the networks, by contrast, are dominated by convolutions where the card is many times
faster.

### 21.1 Several examiners: the job queue (`forensic/jobs.py`)

**What it does.** Every heavy operation started from the interface (render and verify a chain,
each analysis, recorder conversion, Smart Report, triage, camera reference, the review, the
reports) becomes a job in a queue kept in the case database. Jobs run in two lanes:

- the **GPU lane** takes jobs that run a learned model (an AI filter in the chain, an AI
  analysis, or a review or report that will re-run one). It runs **one job at a time** by default
  (`gpu_jobs` in `workbench.ini`, or `FORENSIC_GPU_JOBS`);
- the **CPU lane** takes everything else, **four jobs at a time** by default (`job_workers`, or
  `FORENSIC_JOB_WORKERS`).

When a place in a lane frees up, the next job goes to the examiner with the **fewest jobs
running** in that lane, then to the examiner whose last job **started longest ago**, then to the
oldest request. Each examiner may have at most 50 jobs waiting. Waiting jobs can be cancelled by
their owner or an administrator; running jobs are not interrupted, because a half-finished
render or analysis would leave nothing useful. A job that was running when Lucida stopped
is marked failed on restart, and waiting jobs resume.

**Why two lanes.** The models share one graphics card (an RTX A4000 has 16 GB). Two models
loading at once can exhaust its memory and fail, or thrash, so model jobs are serialised by
default; an administrator can allow two if the models fit twice. Model-free work does not touch
the card, so it should not wait behind a slow model job, and a separate lane lets it continue.Inside a process, inference is also serialised (above), so
the lane mainly keeps several model jobs from queuing up inside a running job while CPU work
waits.

**Why four CPU jobs.** Each job already spreads its work over every core (above), so running
more jobs side by side adds little speed and multiplies the memory in use. Four keeps several
examiners' work moving at once while leaving cores and memory for everyone's interactive
previews; on a 128 GB workstation six is a reasonable setting. More jobs than that mostly compete
for memory bandwidth on large frames.

**Why examiners take turns.** A plain first-come, first-served queue lets one examiner's batch
(for example triage of a 200-item case) hold up every other examiner's single render. Fair
queuing by running-job count, then by time since last turn, gives each examiner a share of the
machine regardless of how much they queued. It is the round-robin idea used by operating-system
and cluster schedulers, reduced to what a single lab machine needs.

**Why it does not change results.** Scheduling decides only when a job runs. Each job reads the
original, splits its work only into independent pieces and records its output hash exactly as
before, so a result is identical however busy the machine was. What a job does is logged under the account that
started it.

**Alternatives considered.**

| Alternative | Why not |
|---|---|
| No queue, run each request at once (the previous version) | Several examiners could overload the machine and its one GPU, and nobody could see what was running. |
| First come, first served | One large batch blocks everyone else. |
| Celery or RQ with Redis | An extra service to install, secure and keep running on an offline machine, for one computer's workload. |
| Strict priorities (for example urgent cases first) | Needs someone to set and police priorities; can starve low-priority work. Can be added later on the same queue table. |

### 21.2 The examiner (`forensic/accounts.py`)

Lucida has no sign-in. Every request acts as one built-in local examiner, stored as a single row
in the `users` table, so the job queue and the audit log keep a stable owner and name. The
first name is taken from `FORENSIC_EXAMINER`, else the operating-system account's full name,
else its login name. The actor recorded in the audit log comes from that row, never from
anything the browser sends; renaming it is itself an audited action, and earlier entries keep
the name they were made under.

---

## 22. Case work: custody, duplicates, search, export packages — `forensic/casework.py`

**Chain of custody.** Every acquisition, verification, transfer, access (download of an original),
export and disposal is a custody event, kept in its own table and also written to the
hash-chained audit log. Examiners record transfers by hand (from, to, location, note). The custody
report for one item is therefore a plain query, and the audit log still proves it was not edited.

**Exact and near duplicates.** Exact duplicates share a SHA-256. Near duplicates use a 64-bit
DCT perceptual hash (Zauner 2010): the picture is reduced to 32×32 grey, transformed by a 2-D DCT,
and the top-left 8×8 coefficients are compared with their median (the DC term is left out of the
median). Two items are reported as a pair when their hashes differ in at most 8 of 64 bits; a
video is represented by its middle frame. The hash survives rescaling and recompression but not
cropping or rotation. A pair is a lead to compare, never a finding.

**Search.** Full-text over case details, filenames, hashes, tags, bookmarks, recorder fields and
metadata. Every search is audited, because searches over people and plates are sensitive.

**Export package.** A ZIP of the chosen originals (re-verified first) and rendered outputs, with
`manifest.json` listing every file's SHA-256 and SHA-512, its source and the operation that made
it. Members are written sorted with fixed timestamps, so the same selection gives byte-identical
member files; only the manifest (who and when) differs between two packages. `verify_package`
lets the recipient check a package against its own manifest.

**Retention, legal hold and disposal.** A case can carry a retention date and a legal hold.
Disposal needs an administrator, no hold, a passed retention date, and the case number typed as
confirmation. Originals no other case uses are deleted; rows, hashes, custody and the audit log
are kept, so the disposal itself stays provable.

**Branches and presets.** A chain can be forked at any step (the parent is recorded), and a
chain's steps can be saved as a named preset and applied to other items; the preset's filter
versions are pinned like any chain.

| Alternative | Why not |
|---|---|
| Average hash or difference hash for near duplicates | Less robust to recompression than the DCT hash for the same cost. |
| Learned image embeddings | A model to validate and pin for a triage aid; the DCT hash is explainable in one sentence. |
| Deleting the whole case on disposal | Destroys the record that the disposal was authorised. |

## 23. Video operations — `forensic/videoops.py`

**Clips.** Three modes, each recorded with the frames requested and the frames delivered:
*copy* (stream copy, cut at key frames, so the clip can start earlier than asked and the record
says so), *lossless* (FFV1, frame-exact) and *h264* (CRF 16, frame-exact, for easy playback).

**Scene changes and repeated frames.** For each pair of consecutive frames: the histogram
distance (half the L1 distance of 64-bin grey histograms, 0–1) and the mean absolute difference
on a 160-pixel-wide luma copy. A scene change is a distance above the threshold; a repeated frame
is a difference below the tolerance (grey levels). Both are leads for review.

**Compare.** MSE, PSNR, SSIM (Wang et al. 2004, Gaussian window σ = 1.5 on luma), histogram
correlation and an absolute-difference map. With *align*, the second image is first registered
to the first by ECC (affine) and the transform is reported.

**Concatenate, sequence to video, processed video.** Recordings are joined by stream copy only
when codec, size, pixel format and rate all match; otherwise each is re-encoded to FFV1 first and
the record says so. A still sequence becomes one frame per image at a stated constant rate. A
chain's processed frame range is encoded at the source rate; the record states whether frames
were dropped, duplicated or generated. Timestamps and audio are never changed silently.

**Audio/video timing.** Each stream's start time and duration from the container, and the
audio-to-video start offset.

## 24. Multi-camera synchronisation — `forensic/sync.py`

Synchronisation never edits media. It records how a recording's own frame time maps onto one
case timeline:

    T = offset + t_local · (1 + drift_ppm · 10⁻⁶)

where t_local is the frame's time measured from the recording's first frame. Every record keeps
the method, its evidence and an uncertainty, and earlier records stay in the history.

| Method | How | Uncertainty recorded |
|---|---|---|
| Reference | One recording anchors the timeline (optionally to a wall-clock time). | As entered. |
| Manual | The examiner enters an offset and the basis for it. | As entered. |
| On-screen clock | The clock time read on a frame anchors the recording. | The clock's resolution (for example ±1 s). |
| One event | The same event (a flash, a door) on frame *a* here and frame *b* in a synchronised recording. | One frame of each recording. |
| Two events | Two matched events give offset and drift (rate error). | One frame of each, propagated. |
| Audio | Cross-correlation of audio envelopes (16 kHz mono, rectified, averaged to 1 ms, slow level changes removed with a 0.5 s moving average). | The 1 ms step, combined with the reference's; plus distance ÷ 343 m/s when the examiner enters a microphone distance difference. |
| Brightness | Cross-correlation of the frame-to-frame change in mean brightness, resampled to 100 Hz on the frames' own times. | The 10 ms step, combined with the reference's. |

Before correlating audio, the envelope is shifted so that sample 0 is at the first video frame's
time, using each stream's start time from the container. Without that, a file whose audio starts
later than its video (common) is out by that delay; the test report found an 11 ms error from
this and it is now covered by a test.

A correlation peak is *strong* when it is at least 1.5 times the next-best peak outside the main
lobe; a weak result must be confirmed by an event. The synchronised view shows the frame of every
camera nearest to one case time, with each camera's offset and uncertainty printed on it.

| Alternative | Why not |
|---|---|
| Trust the recorders' clocks | DVR clocks are routinely minutes off and drift. |
| Rewrite timestamps in the files | Changes evidence; the mapping is enough and is reversible. |
| Generalised cross-correlation (GCC-PHAT) for audio | Sharper peaks, but more sensitive to reverberation differences between cameras; the envelope method is simpler to explain. A candidate for a later version. |

## 25. Detection, tracking and licence plates — `forensic/intel/`

These produce **investigative leads**. Every detection, track and plate reading is stored with
the model, its weights hash, the settings, the hardware profile and the frame it came from, and
starts *unreviewed*.

**Detection.** YOLOX (Apache-2.0, COCO classes) through ONNX Runtime on hash-verified weights.
The size (nano, tiny, s) and the frame sampling come from the hardware profile (§27); the run
records which was used.

**Tracking.** SORT-style tracking by detection (Bewley et al. 2016), deterministic: each track
keeps a constant-velocity estimate of its box (alpha-beta filter, α = 0.6, β = 0.2); predicted
boxes are matched to new detections of the same class greedily by IoU (highest first, at least
0.25). Unmatched detections start tracks; a track unmatched for more than 8 processed frames ends;
tracks with fewer than 3 detections are dropped. Tracking runs on video only; a still image gives
detections without tracks. A track number is not an identity: the examiner merges and splits
tracks and can add boxes by hand.

**Licence plates.**

1. *Localise*: two proposers, character grouping (character-sized components lined up
   horizontally, dark-on-light and light-on-dark) and the morphological black-hat + horizontal
   gradient + closing finder. Candidates are scored on character count and aspect ratio. In a
   detection run, plates are searched in the lower part of each vehicle box (from 30 % of its
   height down), on the frames where that vehicle is largest, upscaled to the profile's size.
   A plate the finder misses can be marked by hand (four corners) and is read the same way.
2. *Rectify*: the four corners are mapped to a fronto-parallel rectangle 64 px high.
3. *Read*: Tesseract on several binarisations and scales; every distinct reading is kept with its
   confidence and how many variants produced it. No character whitelist.
4. *Format rules*: readings are checked against per-country regular expressions. A reading that
   fits only after swapping commonly confused characters (0/O, 1/I, 5/S, 8/B, 2/Z, 6/G) is added
   as a separate, lower-confidence, *format-adjusted* candidate.

Nothing confirms a plate except an examiner: confirm, correct (the machine reading is kept) or
reject. Plate search accepts `*` and `?` wildcards and matches the reviewed text, the machine's
best reading and the alternatives, and says which one matched. In the test report a clear
synthetic plate was read correctly; a real UK plate about 60 px wide and a motion-blurred plate
were not, and stayed in the review queue.

| Alternative | Why not |
|---|---|
| A cloud ALPR service | Sends plates and case material outside the lab. |
| Accepting the top OCR reading automatically | Turns an uncertain reading into a "fact"; the review step is the point. |
| Kalman filter and Hungarian matching | Little gain at CCTV frame rates for this purpose; greedy matching is simpler to explain and fully deterministic. |

## 26. Redaction and verification — `forensic/redaction.py`

A redaction is a document (regions with keyframes, methods, audio choice) kept apart from the
pixels. Rendering makes a new, linked evidence item; the original is untouched.

- *Regions*: rectangles or ellipses with keyframes, linearly interpolated; or regions that follow
  a track (one keyframe per tracked box). For vehicles, `part = plate_zone` covers only the band
  where a plate normally sits: the middle 70 % of the box width and the lower 45 % of its height.
  This is a fixed geometric approximation, not a detection.
- *Methods*: solid mask, Gaussian blur, pixelation.
- *Automatic*: faces (YuNet) and plates (the plate finder at score ≥ 0.45) on every frame.
- *Audio*: keep, mute (silence of the same length) or remove.
- Every video frame is encoded (`-frames:v` equal to the source count; audio is trimmed or padded
  to the video), so a shorter audio track can no longer drop the last frame.

**Verification**, run on the decoded output, frame by frame:

- frame count in equals frame count out;
- each region is obscured: a solid mask must be near-uniform and dark; for blur and pixelation,
  the correlation between the fine detail of source and output (high-pass: image minus a Gaussian
  blur with σ = 1.5) must be at most 0.3. Flat areas, with nothing to hide, are skipped;
- the face detector (score ≥ 0.7) and the plate finder (score ≥ 0.6) run again on the output;
  any hit less than 80 % covered by a region is reported as a possible miss;
- tracked regions have no gap longer than the limit;
- the audio is what was asked for (a muted track must have peak sample 0).

The verification is a check, not a guarantee. In the test report the automatic plate finder
missed a car's plate and the verifier, which uses the same kind of detector, did not flag it;
adding the plate zone of the tracked vehicles covered it. The verifier also flags road markings
and existing pixelation as possible plates; it reports them rather than hiding them, so a person
reviews the copy before release.

| Alternative | Why not |
|---|---|
| Edge energy as the "obscured" test | Pixelation creates new block edges, so correctly pixelated regions failed. |
| Trusting the render without decoding it | The encoder can drop or duplicate frames; only the decoded output shows what a recipient sees. |

## 27. Batch conversion, command line, hardware profiles and sign-in

**Batch conversion** (`forensic/batch.py`). Every file under a folder is identified from its
bytes (the same signatures as §18), converted with one profile and checked. Method *auto*: the
recorder parser when there is one; no conversion for MP4/MOV, Matroska and ASF, which play as
they are; FFmpeg stream copy when the container family is known; carving when only a codec is
found. Output *copy* (compressed frames kept), *h264* (CRF 16) or *ffv1* (lossless); optional
segments. Each item records the input's SHA-256 before and after (a file that changed during
conversion is reported), what was detected, the exact command, each output's hash and frame
count, a frame-count check, and on failure a class (`unsupported_format`, `output_exists`, …).
Outputs are never overwritten; identical inputs are converted once. `manifest.json`,
`manifest.csv` and `manifest.json.sha256` are written at the end.

**Command line** (`forensic/cli.py`, installed as `lucida`): `profile`, `batch scan`,
`batch run`, `verify`, `backup`, `restore`. Exit codes 0 success, 1 partial, 2 usage, 3 failure.
A backup copies the database with SQLite's online backup API (consistent while Lucida runs) and
the data folder into a tar with a manifest of SHA-256s. With `--encrypt` it is AES-256-GCM in
4 MB chunks, each authenticated with its index and a last-chunk flag (so chunks cannot be
reordered, dropped or truncated unnoticed), with the key from the password by scrypt. A restore
goes only into an empty folder, checks every file against the manifest, then re-hashes every
original and verifies the audit chain.

**Hardware profiles** (`forensic/compute.py`). Detection, tracking, plate reading and batch
conversion scale with the machine; classical filters do not (their results are bit-identical
everywhere).

| Profile | Chosen when | Detector | Every n-th frame | Max frames | Parallel conversions | Plate upscale |
|---|---|---|---|---|---|---|
| light | fewer than 4 threads or 8 GB | YOLOX nano | 4 | 1 500 | 1 | 480 px |
| standard | 4+ threads and 8+ GB | YOLOX tiny | 2 | 6 000 | 2 | 640 px |
| high | a usable GPU, or 12+ threads and 24+ GB | YOLOX s | 1 | 20 000 | 4 | 800 px |

`FORENSIC_PROFILE` forces one. Each run records the profile and the settings it used, so a result
can be repeated on another machine by forcing the same profile.

**Optional sign-in** (`forensic/security.py`, `FORENSIC_AUTH=accounts`). Off by default. When on:
scrypt password hashes (n = 2¹⁵, r = 8, p = 1, 16-byte salt, at least 12 characters); five wrong
passwords lock an account for 15 minutes; sessions end after 30 idle minutes
(`FORENSIC_SESSION_MINUTES`) and after 12 hours at most; roles admin, examiner, reviewer and
viewer; each case lists its members, and a refused request is audited.

---

## 28. References

Standards and guidelines

- ASTM E2825-21, Standard Guide for Forensic Digital Image Processing.
- SWGDE, Best Practices for Image Authentication, 2018; Best Practices for Video Authentication,
  2018; Technical Overview for Speed Determination from Video, 2019.
- SWGIT, Section 5: Recommendations and Guidelines for Image Processing, 2010.
- ITU-T T.81 (JPEG); ITU-R BT.601-7; JEITA CP-3451 (Exif 2.3); C2PA Technical Specification 2.x;
  IPTC Digital Source Type vocabulary.

Textbooks

- R. C. Gonzalez and R. E. Woods, *Digital Image Processing*, 4th ed., Pearson, 2018.
- R. Hartley and A. Zisserman, *Multiple View Geometry in Computer Vision*, 2nd ed., Cambridge, 2004.
- H. Farid, *Photo Forensics*, MIT Press, 2016.

Papers (in the order they appear)

- H. Farid, Digital image ballistics from JPEG quantization, Dartmouth TR2006-583, 2006.
- E. Kee, M. K. Johnson and H. Farid, Digital image authentication from JPEG headers, IEEE TIFS 6(3), 2011.
- S. Agarwal and H. Farid, Photo forensics from JPEG dimples, IEEE WIFS, 2017.
- M. K. Johnson and H. Farid, Exposing digital forgeries by detecting inconsistencies in lighting, ACM MM&Sec, 2005.
- M. Chen, J. Fridrich, M. Goljan and J. Lukáš, Determining image origin and integrity using sensor noise, IEEE TIFS 3(1), 2008.
- M. Fontani, T. Bianchi, A. De Rosa, A. Piva and M. Barni, A framework for decision fusion in image forensics based on Dempster-Shafer theory of evidence, IEEE TIFS 8(4), 2013.

- F. N. Fritsch and R. E. Carlson, Monotone piecewise cubic interpolation, SIAM J. Numer. Anal. 17(2), 1980.
- K. Zuiderveld, Contrast limited adaptive histogram equalization, Graphics Gems IV, 1994.
- X. Guo, Y. Li and H. Ling, LIME: low-light image enhancement via illumination map estimation, IEEE TIP 26(2), 2017.
- G. Buchsbaum, A spatial processor model for object colour perception, J. Franklin Inst. 310(1), 1980.
- R. Keys, Cubic convolution interpolation for digital image processing, IEEE TASSP 29(6), 1981.
- D. C. Brown, Decentering distortion of lenses, Photogrammetric Engineering 32(3), 1966.
- Z. Zhang, A flexible new technique for camera calibration, IEEE TPAMI 22(11), 2000.
- G. de Haan and E. B. Bellers, Deinterlacing: an overview, Proc. IEEE 86(9), 1998.
- J. W. Tukey, *Exploratory Data Analysis*, Addison-Wesley, 1977.
- C. Tomasi and R. Manduchi, Bilateral filtering for gray and color images, ICCV 1998.
- A. Buades, B. Coll and J.-M. Morel, A non-local algorithm for image denoising, CVPR 2005.
- K. Dabov, A. Foi, V. Katkovnik and K. Egiazarian, Image denoising by sparse 3-D transform-domain collaborative filtering, IEEE TIP 16(8), 2007.
- N. Wiener, *Extrapolation, Interpolation, and Smoothing of Stationary Time Series*, MIT Press, 1949.
- W. H. Richardson, Bayesian-based iterative method of image restoration, JOSA 62(1), 1972.
- L. B. Lucy, An iterative technique for the rectification of observed distributions, Astron. J. 79, 1974.
- N. Dey et al., Richardson-Lucy algorithm with total variation regularization for 3D confocal microscope deconvolution, Microsc. Res. Tech. 69(4), 2006.
- L. I. Rudin, S. Osher and E. Fatemi, Nonlinear total variation based noise removal algorithms, Physica D 60, 1992.
- Y. Wang, J. Yang, W. Yin and Y. Zhang, A new alternating minimization algorithm for total variation image reconstruction, SIAM J. Imaging Sciences 1(3), 2008.
- R. Fergus et al., Removing camera shake from a single photograph, SIGGRAPH 2006; A. Levin et al., Understanding and evaluating blind deconvolution algorithms, CVPR 2009; D. Krishnan, T. Tay and R. Fergus, Blind deconvolution using a normalized sparsity measure, CVPR 2011.
- G. D. Evangelidis and E. Z. Psarakis, Parametric image alignment using enhanced correlation coefficient maximization, IEEE TPAMI 30(10), 2008.
- M. Irani and S. Peleg, Improving resolution by image registration, CVGIP: Graphical Models and Image Processing 53(3), 1991.
- S. Farsiu, M. D. Robinson, M. Elad and P. Milanfar, Fast and robust multiframe super resolution, IEEE TIP 13(10), 2004.
- C. Liu and W. T. Freeman, A high-quality video denoising algorithm based on reliable motion estimation, ECCV 2010.
- T. Kroeger, R. Timofte, D. Dai and L. Van Gool, Fast optical flow using dense inverse search, ECCV 2016.
- C. Dong, C. C. Loy and X. Tang, Accelerating the super-resolution convolutional neural network, ECCV 2016.
- W. Shi et al., Real-time single image and video super-resolution using an efficient sub-pixel convolutional neural network, CVPR 2016.
- X. Wang, L. Xie, C. Dong and Y. Shan, Real-ESRGAN: training real-world blind super-resolution with pure synthetic data, ICCV Workshops 2021; X. Wang et al., ESRGAN: enhanced super-resolution generative adversarial networks, ECCV Workshops 2018.
- W. Wu, H. Peng and S. Yu, YuNet: a tiny millisecond-level face detector, Machine Intelligence Research 20, 2023.
- N. Krawetz, A picture's worth: digital image analysis and forensics, Black Hat USA, 2007.
- H. Farid, Exposing digital forgeries from JPEG ghosts, IEEE TIFS 4(1), 2009.
- T. Bianchi and A. Piva, Image forgery localization via block-grained analysis of JPEG artifacts, IEEE TIFS 7(3), 2012.
- Z. Lin, J. He, X. Tang and C.-K. Tang, Fast, automatic and fine-grained tampered JPEG image detection via DCT coefficient analysis, Pattern Recognition 42(11), 2009.
- W. Luo, Z. Qu, J. Huang and G. Qiu, A novel method for detecting cropped and recompressed image block, IEEE ICASSP 2007.
- T. Bianchi and A. Piva, Detection of nonaligned double JPEG compression based on integer periodicity maps, IEEE TIFS 7(2), 2012.
- J. Lukáš, J. Fridrich and M. Goljan, Digital camera identification from sensor pattern noise, IEEE TIFS 1(2), 2006.
- M. Goljan, J. Fridrich and T. Filler, Large scale test of sensor fingerprint camera identification, Proc. SPIE 7254, 2009.
- M. Goljan and J. Fridrich, Camera identification from cropped and scaled images, Proc. SPIE 6819, 2008.
- A. C. Gallagher and T. Chen, Image authentication by detecting traces of demosaicing, CVPR Workshops 2008.
- P. Ferrara, T. Bianchi, A. De Rosa and A. Piva, Image forgery localization via fine-grained analysis of CFA artifacts, IEEE TIFS 7(5), 2012.
- M. Kirchner, Fast and reliable resampling detection by spectral analysis of fixed linear predictor residue, ACM MM&Sec 2008.
- A. C. Popescu and H. Farid, Exposing digital forgeries by detecting traces of resampling, IEEE TSP 53(2), 2005.
- U. Ojha, Y. Li and Y. J. Lee, Towards universal fake image detectors that generalize across generative models, CVPR 2023.
- D. Cozzolino et al., Raising the bar of AI-generated image detection with CLIP, CVPR Workshops 2024.
- B. Mahdian and S. Saic, Using noise inconsistencies for blind image forensics, Image and Vision Computing 27(10), 2009.
- S. Pyatykh, J. Hesser and L. Zheng, Image noise level estimation by principal component analysis, IEEE TIP 22(2), 2013.
- D. L. Donoho and I. M. Johnstone, Ideal spatial adaptation by wavelet shrinkage, Biometrika 81(3), 1994.
- I. Amerini, L. Ballan, R. Caldelli, A. Del Bimbo and G. Serra, A SIFT-based forensic method for copy-move attack detection and transformation recovery, IEEE TIFS 6(3), 2011.
- J. Fridrich, D. Soukal and J. Lukáš, Detection of copy-move forgery in digital images, DFRWS 2003.
- V. Christlein, C. Riess, J. Jordan, C. Riess and E. Angelopoulou, An evaluation of popular copy-move forgery detection approaches, IEEE TIFS 7(6), 2012.
- J. Immerkær, Fast noise variance estimation, CVIU 64(2), 1996.
- L. Li et al., Face X-ray for more general face forgery detection, CVPR 2020.
- D. Vázquez-Padín et al., Detection of video double encoding with GOP size estimation, IEEE WIFS 2012.
- W. Wang and H. Farid, Exposing digital forgeries in video by detecting double MPEG compression, ACM MM&Sec 2006; Exposing digital forgeries in video by detecting duplication, ACM MM&Sec 2007.
- A. Criminisi, I. Reid and A. Zisserman, Single view metrology, IJCV 40(2), 2000.
- G. Terzakis and M. Lourakis, A consistently fast and globally optimal solution to the perspective-n-point problem (SQPnP), ECCV 2020.

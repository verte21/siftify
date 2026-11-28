# Siftify

**100% offline macOS file & folder organizer powered by Apple Silicon Metal, Apple `Vision`, `PDFKit`, and calibrated Bayes deferral.**

Most folder cleaners only look at file extensions — so `IMG_9042.png`, `scan_02.pdf`, `attachment_04.pdf`, `document_final_v3.docx`, and `download (4).stl` all end up dumped into generic `Images` or `Documents` buckets.

**Siftify** inspects what is *inside* each loose file directly on your Mac (with zero cloud calls and zero internet required), routes confident matches into your own Mac folders or tidy subfolders, and **leaves ambiguous files safely untouched** instead of guessing.

<p align="center">
  <img src="./docs/screenshots/siftify-walkthrough.png" alt="Siftify macOS Walkthrough — Drop Portal, Live Orbital Sifting, Folder Stacks Preview, File Inspector, and 1-Click Undo" width="880" />
</p>

<table align="center">
  <tr>
    <td align="center" width="50%">
      <a href="./docs/screenshots/siftify-glass.png">
        <img src="./docs/screenshots/siftify-glass.png" alt="Siftify Folder Stacks Preview" width="430" />
      </a>
      <br />
      <sub><b>Folder Stacks Preview</b> · Symmetrical stacks, Mac folder links &amp; 0 ms Carefulness</sub>
    </td>
    <td align="center" width="50%">
      <a href="./docs/screenshots/siftify-home.png">
        <img src="./docs/screenshots/siftify-home.png" alt="Siftify Drop Portal &amp; Into Your Folders Dock" width="430" />
      </a>
      <br />
      <sub><b>Drop Portal &amp; Mac Folders Dock</b> · Link existing Finder folders + Speed &amp; Cooling</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <a href="./docs/screenshots/siftify-inspector.png">
        <img src="./docs/screenshots/siftify-inspector.png" alt="Siftify Per-Stack File Inspector" width="430" />
      </a>
      <br />
      <sub><b>Per-File Clues Inspector</b> · Human-readable X-Ray signals &amp; destination overrides</sub>
    </td>
    <td align="center" width="50%">
      <a href="./docs/screenshots/siftify-pro.png">
        <img src="./docs/screenshots/siftify-pro.png" alt="Siftify Pro Workbench" width="430" />
      </a>
      <br />
      <sub><b>Siftify Pro Workbench</b> · Full X-Ray payload, probability bars &amp; Bayes slider</sub>
    </td>
  </tr>
</table>

---

## Highlights

- **Multi-Stage Native macOS Pipeline:**
  - **Stage 0 Instant Format Routing (`< 1 ms`):** Deterministically routes unambiguous container formats (`.stl`, `.3mf`, `.dmg`, `.pkg`, `.bbl`, source code, audio/video) without waking the LLM unless competing custom rules apply.
  - **Apple `Vision.framework` (`Neural Engine`):** Extracts fast OCR (`VNRecognizeTextRequest`), layout coverage, face counts, QR/barcodes, and visual scene tags (`VNClassifyImageRequest`) on screenshots, receipts, and camera photos.
  - **`PDFKit` + Scanned PDF OCR Fallback:** Extracts multi-page text, title, author, and subject — automatically falling back to Apple `Vision` OCR on scanned PDFs.
  - **Office, Ebooks, & iWork:** Reads `.docx`/`.doc`/`.rtf`/`.odt`, `.pptx` slide decks, `.xlsx` workbooks, `.epub` chapters, and `.pages`/`.key`/`.numbers` previews.
  - **Download Provenance (`kMDItemWhereFroms`):** Rescues opaque filenames like `download (4).stl` by inspecting the exact domain Safari or Chrome downloaded them from (`printables.com`, `arxiv.org`, `betafpv.com`, `stripe.com`).
  - **3D Models, Archives, & Hobby RC FPV:** Inspects `.zip`/`.3mf` central directories, `.stl` headers, `Betaflight` CLI dumps, `BetaFPV` flight controller pinouts, and Blackbox `.bbl` headers.
- **Two Standalone Native macOS Apps (Zero Python Required):**
  - **`Siftify.app`** — Calm Liquid Glass interface built for everyday Mac users: drag-and-drop folder portal, `"Into Your Folders"` Mac directory dock, adaptive `Speed & Cooling` presets (`Cool & Quiet` · `Balanced` · `Fast`), `0 ms` carefulness switcher (`Relaxed` · `Balanced` · `Extra Careful`), per-file inspector, and 1-click Undo (`⌘Z`).
  - **`Siftify Pro.app`** — Power-user workbench with full File X-Ray payload inspection, top-level & subfolder probability bars, continuous Bayes cost-ratio tuning, and custom category/subtag prompt authoring.
- **Calibrated Bayes Deferral (Never Guesses):**
  - Moves a file into folder $k$ only when expected risk beats deferring ($p_k > 1 - \frac{c_{\text{defer}}}{c_{\text{wrong}}}$). At default `Balanced` (`wrong = 2.2, defer = 1.0`, `>= 54.5%`), mystery files stay safely in place.
- **Hardware-Adaptive Local Metal Engine:**
  - Bundles a self-contained Apple Silicon Metal inference engine (`llama-server` + `ggml`, strictly bound to `127.0.0.1` with `--offline`) that scales inference slots and KV cache automatically to your Mac's unified memory and performance cores.
  - Downloads calibrated `basal-2.0-mini-Q8_0.gguf` (`1.70 GB`) on first launch, or runs **any local `.gguf` chat model** (`Qwen3`, `Llama-3.2`, `Gemma-3`, `SmolLM2`) via `SIFTIFY_MODEL_PATH`.

---

## Quickstart (Standalone macOS Apps)

Build and launch **`Siftify.app`** (Liquid Glass app):

```bash
bun run app
```

Build and launch **`Siftify Pro.app`** (X-Ray & Probability Workbench):

```bash
bun run pro
```

> **Privacy by Default:** Neither app pre-selects `~/Downloads`, `~/Desktop`, or `~/Documents` on launch, so macOS never prompts for folder permissions until you explicitly pick or drop a folder.

---

## Using Another Local `.gguf` Classifier

`ClassifierService` (`macos/Sources/SiftifyCore/ClassifierService.swift`) is decoupled from any single model:
- **Default (Calibrated):** Uses `basal-2.0-mini-Q8_0.gguf` stored in `~/Library/Application Support/Siftify/models/` with single-token logprob readout and `CALIBRATION.llamacpp.json` bucket temperature scaling.
- **Custom `.gguf` Model:** Point `SIFTIFY_MODEL_PATH` at any instruction-tuned `.gguf` file on disk (`Qwen3`, `Llama-3.2`, `Gemma-3`, etc.) — `ClassifierService` dynamically resolves option-code token IDs via `/tokenize` and scores folder probabilities in a single forward pass:

```bash
SIFTIFY_MODEL_PATH=~/Models/Qwen3-1.7B-Q8_0.gguf open build/Siftify.app
```

---

## CLI Companion (`siftify`)

If you prefer sorting from the terminal against a local MLX server:

```bash
bun run setup
```

Start the local Apple Silicon classifier server in one tab:

```bash
bun run serve
```

Run a safe dry-run on generated sample files or any folder (scans all top-level files by default):

```bash
bun run demo
```

```bash
bun run sift ~/Downloads
```

Apply confident moves (and revert anytime with `--undo`):

```bash
bun run sift ~/Downloads --apply
```

```bash
bun run sift --undo
```


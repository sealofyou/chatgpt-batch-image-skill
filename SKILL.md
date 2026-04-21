---
name: chatgpt-batch-image
description: Use when generating multiple ChatGPT web images from a prompt list or prompt markdown file and saving them locally with a stable sequential workflow.
---

# ChatGPT Batch Image

## Overview

Generate ChatGPT web images in a conservative sequential lane and save local artifacts for each item.

This skill uses ChatGPT web generation plus a direct same-origin image fetch from the conversation page. It is designed to keep working even when the UI is slow or partial failures happen.

## When to Use

- A user wants multiple ChatGPT images from a prompt list
- The source is a prompt markdown file or a JSON manifest
- The job needs local image files, ChatGPT links, and result logs
- ChatGPT image generation should keep running even if some items hit limits or fail

## Hard Rules

1. **Concurrency is fixed at `1`**
2. Do not expose a user option to increase concurrency
3. Process items strictly one by one
4. Save per-item artifacts even on failure
5. If an item hits a limit or cannot produce an image, mark it and continue

## Supported Inputs

### Prompt Markdown

Use a markdown file with sections like:

- `### 中文锚点`
- `### 负面约束`
- `## 提示词 01｜名称`

### JSON Manifest

Use a JSON file when prompts are already structured.

## Default Workflow

1. Run `opencli doctor`
2. Build a full prompt from:
   - unified requirements
   - anchor prompt
   - negative constraints
   - item prompt
3. Call `opencli chatgpt image "<prompt>" --sd true`
4. Capture the ChatGPT conversation link
5. Open the conversation link
6. Poll the page for generated image URLs from ChatGPT's same-origin content endpoint
7. Fetch the image and save it locally
8. Move to the next item only after the current item is complete

## Scripts

- `scripts/run-chatgpt-batch-image.ps1`
  Purpose: run a full sequential batch from markdown or JSON
- `scripts/export-chatgpt-conversation-image.ps1`
  Purpose: open a ChatGPT conversation and save one generated image locally

## Usage

### Run from prompt markdown

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-chatgpt-batch-image.ps1 `
  -PromptFile "E:\workspace\video\...\生图提示词.md" `
  -AspectRatio "16:9" `
  -Style "flat-illustration"
```

### Run from JSON manifest

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-chatgpt-batch-image.ps1 `
  -ManifestPath .\templates\job.example.json
```

## Output Contract

Each batch directory should contain:

- generated image files
- `results.json`
- `results.jsonl`
- `job.snapshot.json`

Each item result should include:

- `id`
- `name`
- `status`
- `link`
- `file`
- optional note such as dimensions or failure cause

## Common Mistakes

- Running multiple ChatGPT image jobs in parallel  
  Fix: do not. This skill is intentionally single-threaded.
- Treating a returned conversation link as a saved image  
  Fix: fetch and store the actual image file.
- Stopping the whole batch when one item fails  
  Fix: mark the failure and continue.

## Notes

- Keep output under a dedicated batch directory
- The runner forces `CI=1` for cleaner `opencli` output
- If a user asks for faster throughput, do **not** raise concurrency; keep it at `1`

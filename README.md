# chatgpt-batch-image-skill

A public reusable skill package for sequential ChatGPT web batch image generation.

## What It Does

This repository packages a single skill, `chatgpt-batch-image`, for cases where:

- you have a list of prompts
- you want local image files
- ChatGPT web image generation fits your workflow
- some items may hit usage limits and should be skipped without killing the whole batch

## Why Sequential

This skill keeps **concurrency fixed at `1`** by design.

The goal is stability and predictable browser automation, not maximum throughput.

## Repository Contents

- `SKILL.md`
- `scripts/run-chatgpt-batch-image.ps1`
- `scripts/export-chatgpt-conversation-image.ps1`
- `templates/job.example.json`
- `templates/prompt-markdown.example.md`

## Requirements

- Windows PowerShell
- `opencli` installed and working
- Chrome running
- OpenCLI Browser Bridge extension connected
- ChatGPT already logged in
- ChatGPT web set to an English UI if your local OpenCLI adapter still depends on English selectors

Check the environment first:

```powershell
opencli doctor
```

## Install as a Skill

If you use `skills`:

```powershell
npx skills add sealofyou/chatgpt-batch-image-skill -g -y
```

## Run from Prompt Markdown

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-chatgpt-batch-image.ps1 `
  -PromptFile "E:\workspace\video\...\生图提示词.md" `
  -AspectRatio "16:9" `
  -Style "flat-illustration"
```

## Run from JSON Manifest

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-chatgpt-batch-image.ps1 `
  -ManifestPath .\templates\job.example.json
```

## Output

Each batch writes:

- local image files
- `results.json`
- `results.jsonl`
- `job.snapshot.json`

## Current Status

Validated locally against a real ChatGPT web workflow, including:

- prompt markdown parsing
- sequential generation
- ChatGPT conversation link capture
- direct image fetch from ChatGPT conversation pages
- graceful `limit_or_quota` handling when free plan generation is exhausted

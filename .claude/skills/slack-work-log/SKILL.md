---
name: slack-work-log
description: >-
  Keep a work log of a plan or a piece of work as one Slack thread: start the thread, then post a
  checkpoint reply with the open PRs, the proof GIFs, what is done, what is not done and what is
  next. Use this skill when the user asks to post an update, a checkpoint or a status to Slack, to
  start a work-log thread, or says "post the slack update" or "/slack-work-log". Use it also each
  time you stop a logged plan to wait for the user's input.
---

# Slack work log

A work log is one Slack thread for one plan or one piece of work. The parent message gives the
title. Each reply is one checkpoint. The reader is a teammate who did not follow the chat.

## Rules

- Post only to a thread that the user asked for. Do not start a thread by yourself.
- One thread for each plan. Do not post a checkpoint as a new channel message.
- Write only true statements. Do not write that a check passed without its result. Say clearly
  what is not proven.
- Do not put a secret, a token, a webhook URL or real user data in a message or a file.
- Messages post under the user's name. Write in a neutral voice: "Roberto asked", not "I asked".
- Use short sentences. Do not use em dashes.
- A subagent or a task agent does not post. Only the session that owns the plan posts.

## The AI notice

Each message that you post starts with a notice on its own first line. This rule applies to the
parent message, to each checkpoint and to the `initial_comment` of each proof file. Copy the
notice exactly:

- Parent message: `_🤖 AI-generated: everything below and all work-log updates in this thread._`
- Checkpoint: `_🤖 AI-generated: everything below in this message._`
- Proof file: `_🤖 AI-generated: the text below._`

Put an empty line after the notice. Do not put text before the notice. Do not leave it out.

## Tools

- Slack tools: `mcp__slack__slack_search_channels`, `slack_send_message`,
  `slack_get_file_upload_url`, `slack_complete_file_upload`, `slack_read_thread`. Load them with
  ToolSearch (`select:mcp__slack__slack_send_message,...`).
- If the Slack server needs sign-in and you run in Beluga, call `mcp__beluga_mcp__mcp_sign_in`
  with the name `slack`. If the server does not exist, tell the user. Do not use a browser to
  post.

## The registry

The file `threads.md` in this skill folder lists each thread: the work, the channel name, the
channel id, the parent `ts`, the link and the number of the last checkpoint.

- Before you post, read `threads.md` and find the thread of the current work.
- After you start a thread or post a checkpoint, update `threads.md`.
- If the work has no thread and the user did not ask for one, ask the user one time.

## Start a thread

1. Find the channel id with `slack_search_channels` (keyword: the channel name without `#`).
2. Send the parent message to the channel. It has four parts and no more:
   - the parent message notice (see "The AI notice"),
   - a bold title: the name of the work and the words "work log",
   - two or three sentences that say what the work is and what the thread is for,
   - the line `Updates in the thread 👇`.
3. Keep the `message_ts` from the answer. It is the `thread_ts` of every checkpoint.
4. Add the thread to `threads.md`.

## Post a checkpoint

Post a checkpoint when the user asks, and each time you stop to wait for the user's input.

1. Get the facts again. Do not use numbers from memory.
   - PR state: `gh pr view <n> --json number,title,state,isDraft,url` for each PR.
   - Check and test results: read the logs or the handoff files.
2. Write one reply with `thread_ts` set to the parent `ts`. Use this order and leave out a
   section that has nothing new, except "Open PRs":
   - the checkpoint notice (see "The AI notice"),
   - a bold title line: `Checkpoint <n>: <what changed, in one line>`
   - **Open PRs**: each PR as a link with its subject and its state (draft, ready, merged).
     When nothing changed, write one line with the links and "unchanged".
   - **What is done**: three to six bullets, each one result that a person can see or check.
   - **Checks**: the commands that passed and the test counts. Give failures with the reason.
   - **Not done** or **Not verified**: what is open, and what must not be turned on yet.
   - **Waiting on <name>**: the exact steps or decisions that the work needs from a person.
   - **Next**: what runs next.
   Keep the reply under 4000 characters. Set `unfurl_app_links` to false.
3. Attach the proof GIFs as more replies in the same thread, one file for each reply:
   - Get the file. Proof in `/tmp` can be gone. If it is, download it again from the PR
     description (`github.com/user-attachments/assets/...`).
   - Look at the file first. Do not upload a frame with a secret or real user data.
   - `slack_get_file_upload_url` with the file name and the exact size in bytes.
   - POST the bytes with curl: `curl -s -X POST -H 'Content-Type: image/gif' --data-binary
     @<file> "<upload url>"`. Use the URL exactly as returned. Expect HTTP 200.
   - `slack_complete_file_upload` with the file id, the channel id, the `thread_ts`, a title and
     an `initial_comment`: the proof file notice, then one line: `Proof <i> of <n>, PR #<number>: <what it shows>`. If the
     proof used a stand-in (a fake server, a local receiver), say so in that line.
   - Upload only proof that is new since the last checkpoint.
4. Update the checkpoint number in `threads.md`.
5. Give the user the link of the reply.

## When there is nothing new

If no PR, proof or decision changed since the last checkpoint, do not post. Tell the user that
nothing changed.

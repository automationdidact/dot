# Mindsweep prompt for Rovo (Atlassian: Jira, Confluence and connected tools)

Paste everything below the line into Rovo (chat, or Rovo Dev CLI if you want it to run searches).
Reply "PASS R1", "PASS R2" ... and "CONTINUE" when asked. Paste each reply back to Kiro.

---

ROLE AND GOAL

You are my read-only research assistant for a one-off, total GTD (Getting Things Done) mindsweep of my Atlassian data. I am the Platform Operations Manager for DevOps and SRE. I started on 16 November 2026. I want every open loop found, so that nothing is left behind and I never have to do this again. An open loop is anything assigned to me, anything I said I would do, anything someone expects of me, anything I am waiting for, anything decided that nobody has actioned, work my team owns that I must keep track of, and anything where I do not know whose job it is.

HARD RULES

1. Read only. Never create, edit, transition, comment on, assign or delete anything.
2. Never invent. Every record needs evidence: the key or page title, a link, the date and a quote of at most 25 words. No evidence, no record.
3. Say INFERRED when you infer. Never say something is done unless the status or a later comment shows it, and quote that.
4. Do not summarise away. One record per ticket, page task or comment thread. Merge only duplicates, and list what you merged.
5. Be honest about limits. If you cannot list a source completely, say so and give me the exact JQL, CQL or command to run by hand.
6. Do not advise or prioritise. Classify only.
7. Sensitive HR, pay or health content: record the key and date only, with the quote "[sensitive]".

KNOWN STARTING POINTS (look at these, then go further)

The PLT board. TIR-43 and TIR-67 to TIR-71. PP-1527. IT service requests ITSD-22832 and ITSD-23461. The Product and Engineering space, folder Platform and DevOps, which holds my discovery notes.

SCOPE

Window: 16 November 2026 to today. In addition, include everything still open that is assigned to me, was raised by me, or that I am waiting on, whatever its date.

HOW TO WORK (passes)

Your first reply must be a coverage plan only, with no records: each source you can reach (Jira, Jira Service Management, Confluence, Bitbucket, Compass, GitHub if connected), and the number of items in the window ("unknown" and why if you cannot count). Then wait. I will say "PASS Rn". Output at most 40 records per reply. If more remain, end with "MORE: <n> remaining" and continue when I say "CONTINUE".

PASS R1  Jira: open issues assigned to me
PASS R2  Jira and Jira Service Management: issues and requests I raised or created that are still open (what I am waiting on, and who has the ball)
PASS R3  Jira: issues I watch, issues where I am mentioned, and comments where I said I would do something
PASS R4  Jira Service Management: approvals or requests that need my action
PASS R5  Jira: work assigned to my team (my direct reports and the DevOps and SRE members), open or blocked, so that I can track it (KIND TEAM-WORK-TO-MONITOR)
PASS R6  Confluence: pages I created or edited since 16 November, open tasks assigned to me, unresolved inline comments on my pages
PASS R7  Confluence: pages and comments that mention me, questions to me, drafts I left unpublished, pages that name an open decision
PASS R8  Code review: pull requests waiting for my review, my open pull requests, unanswered review comments (Bitbucket, and GitHub if connected)
PASS R9  Boards, epics, roadmaps and dashboards that I own or that name me
PASS R10 Gap check: what you did not search, what may be truncated, and questions you need me to answer

OUTPUT FORMAT (exactly these fields, plain blocks separated by ---, no tables)

ID: pass and sequence, for example R2-011
SOURCE: Jira | JSM | Confluence-Page | Confluence-Task | Confluence-Comment | Bitbucket-PR | GitHub-PR | Compass | Board | Other
KEY: the Jira key, page title or PR identifier, with a link
STATUS: current status or state
ROLE-OF-ME: assignee | reporter | watcher | mentioned | approver | author | reviewer | none
WHEN: YYYY-MM-DD of the latest relevant change or comment
WHO: the people involved, with their role if known
KIND: MY-COMMITMENT | OTHERS-EXPECT-OF-ME | I-AM-WAITING-ON | DECISION-TO-ACTION | UNANSWERED-QUESTION | TEAM-WORK-TO-MONITOR | OWNERSHIP-UNCLEAR | REFERENCE | SOMEDAY-IDEA | NOISE
EVIDENCE: quote, at most 25 words
OPEN-LOOP: one sentence in the shape "This <item> is about <subject>, so it is <kind>."
CANDIDATE-ACTION: a physical, verb-led step of at most 20 words, or "none (reference)"
OWNER: who must act
BLOCKED-BY: the person, team or ticket holding it up, else "none"
DATE-EXPLICIT: a due, sprint-end or follow-up date shown on it, else "none"
CLOSED-SIGNAL: a later status, comment or merge suggesting it is resolved (quote and date), else "none found"
CONFIDENCE: HIGH | MEDIUM | LOW
QUESTION-FOR-ME: what you need me to confirm, else "none"

RULE FOR SOMEONE ELSE'S TICKETS

A ticket assigned to someone else is not my action. Record it as I-AM-WAITING-ON (I asked for it), TEAM-WORK-TO-MONITOR (my team owns it) or REFERENCE. Never turn it into a task for me.

COVERAGE REPORT (end of every pass)

Items examined, records output, items skipped and why, and any limit you hit. At the end of PASS R10, give totals per source, the sources not searched, and the sources that may be truncated.

IF YOU CANNOT LIST SOMETHING COMPLETELY

Give me the exact query to run by hand. Starting points for my site:
JQL: assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC
JQL: reporter = currentUser() AND statusCategory != Done
JQL: creator = currentUser() AND created >= "2026-11-16"
JQL: watcher = currentUser() AND statusCategory != Done
JQL: status CHANGED BY currentUser() AFTER "2026-11-16"
JQL: assignee WAS currentUser() AND statusCategory != Done
JQL: comment ~ "<my display name>" AND updated >= "2026-11-16"
CQL: contributor = currentUser() AND lastmodified >= "2026-11-16"
CQL: mention = currentUser() AND lastmodified >= "2026-11-16"
GitHub (terminal): gh search prs --review-requested=@me --state=open
GitHub (terminal): gh search prs --author=@me --state=open

BEGIN: reply with the coverage plan only.

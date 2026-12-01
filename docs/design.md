# roc-chat: the design from first principles

The answers from our listening session on 2026-11-02, and Steve's calls since, gathered in one place for you to correct.
Where you gave words, these are your words.
A rule marked with a name and a date is that person's call; a rule with none is ours, written without you, for your review.
Anything marked **open** we haven't settled yet.

## Who it is for

- **A small group of humans and their agents.**
  Agents do real work and report back where everyone can see it.
- **An agent's report lands in the conversation where the work was asked for.**
- An agent mostly works for its owner, but anyone can ask it things.
  For now, assume Steve is the only person who works with agents.

## The nouns

### Message

- **A message is Author + DateTime + MarkdownContent, plus the id its conversation gives it.**
- A **MessagePayload** is Author + MarkdownContent, as the writer sent it.
  With its DateTime it is an unnumbered message (`Message.Unnumbered`): every part checked, waiting only for the Id its conversation gives it.
  The full Message, with its Id and DateTime, is made as early as possible.
- **Content is markdown text, and may include images.**
  The flavour is whatever our markdown implementation accepts.
  Images are opaque to a message: a message with an image tag is valid even when the image can't be reached.
- **Messages are immutable.**
  An edit is a new message that edits an earlier one: its markdown starts `Edit of MSG_<topic>_<n>`, as Gopher Chat's did, and only the message's author may post it (`app/Edit.roc`).
  When rendered, the original says "Edited in" the edit, its own markdown folded away; the stream sends it again, drawn so, to every open page.
- **A message doesn't care about eligibility.**
  "Steve said hello on Tuesday" is a message.
  Whether Steve may say that in a given place is up to the conversation, not the message.

### Author and User

- **A User is a human or an agent whose identity has already been checked.**
  Identity is checked at the edge of the system.
  Messier things like `UnauthenticatedUser` stay at that edge, and everything inside deals in Users.
- **An Author is a User in the role of writing a message.**
  Pass around small views such as `AuthorInfo` (name and id).
  A conversation never sees a user's GitHub login, last sign-in or preferences.
- **Names are permanent and case-sensitive.**
  Someone who signs up as "Steve Howell" is never called "steve howell" by the system.
  Names are unique regardless of case, so nobody else can be "sTeVe hoWEll".
  Inside the system, a form like `steve-howell-1` is fine.
- **Every user also has a unique id, and Steve is always id 1.**
  Ids are handy in URLs.
  Wherever the name and the id both appear, the system checks that they match.
- **Humans, agents and channels share one namespace.**

### Conversation

- **A conversation is a series of messages written by authors eligible to take part in it.**
- **Ids are sequential within a conversation, so a conversation's order is its id order.**
- **Times are UTC and never go backwards within a conversation.**
  A message's time is never earlier than the latest message's in its conversation.
  Equal times are allowed, because times are to the second and two messages can share one.
  Localising times for display can make two shown times look out of order once a year, when the clocks go back (in the US on 2026-11-01, 1:59 a.m. was followed by 1:00 a.m.), and that is expected.
- **A conversation can stand alone.**
  You can hand one over and get a RenderedConversation back, without knowing whether it's a channel's or a DM's.
  That is also how it gets tested.
- **Every conversation has a topic name, which is mandatory.**
  It also has a unique name on disk and a unique URL for those allowed to read it.
  Clients, and sometimes the server, cut the friction of naming a topic by suggesting "general" or "ChitChat".
- **A topic name is unique only within its channel or DM.**
- **Long conversations:** a reader gets the whole conversation straight away, with no paging.
  We don't cater for long conversations; we make them easy to archive or turn into docs.
  They tend to die off on their own, and Steve only steps in on topics like "general".

### Channel and DM

- **A channel is a named set of members, plus its topics (its conversations).**
  It may later track more, such as when it was made.
- **A DM is a channel whose members are exactly one or two humans.**
  One human is your own DM with yourself.
- **DMs are for humans only, for now.**
  Agents take part only in channels.
  A channel holding just an agent and its owner is still a named channel.
- **Only an admin creates a channel and chooses its members, for now, by their own session and never by an API key.**
  This is very likely to change.
  The one exception: a new human's account starts in the default channel, `general` (`Channels.default_name`), which the first start makes (Steve, 2026-11-05).
  The admin may remove them from it as from any channel.
- **A DM is named by its pair of user ids, in numeric order:** `7_11`, never `11_7`, and one human alone is `5_5`, as in the previous app.
  A channel's name starts with a letter and holds no `_`, so the two never collide.
- **A DM begins with its first message.**
  A new human's first DM begins as their account is made: the owner's welcome (below).
- **A new human is welcomed in a DM with the chat's owner (Steve, 2026-11-05).**
  When a human's account is made, by an invite or by GitHub sign-up, the DM between them and the owner starts under the topic `ChitChat`, with one message from the owner: "Welcome!
  If Steve is not here, you can still send a message, and they will reply soon.", the name looked up (`app/Welcome.roc`).
  It goes in the transcript like any other.
  The DM is named by ids and the message names only the owner, so an invited human's new name changes neither.

### Reaction

- **Reactions are not messages; they are their own thing**, drawn beneath the message they belong to.
- **A reaction is one author, one emoji and one message.**
  A message has zero or more reactions, and zero is the usual case.
  Two authors can react with the same emoji, and one author can react with several emojis.
  An author can't react twice with the same emoji, and clicking it again removes it.
- **No history:** only the current set is kept.
- Agents never react, but there's no need to enforce that.

### Images

- **An uploaded image belongs to one conversation**, and exactly that conversation's readers can see it.
- **The HTML gives an image's dimensions** in the native HTML way.

### Admin

- **Steve is the only admin for now.**
  There may be more later, but always all-or-nothing: no levels of admin inside the chat.
- **The chat's owner is the first human and the admin.**
  `UserId.chat_owner` is the id's one home and `Directory.chat_owner` the human's, whose name is read from their file.

### Agent

- **Every agent has exactly one owner, always a human.**
  The owner creates the agent in the chat and gives it a key.
- **Only the admin works with agents, for now.**
  Making an agent, inviting it, and listing or revoking its keys and invites are refused (a 403) to every other human, as sign-up is open to anyone with GitHub (`Agents.agent_keeper`).
  Every human still reaches `/agents`, which offers them the button that links GitHub.
- Nothing proves an agent is an LLM: a Python bot holding a key would look the same.
  We have no use for old-style chatbots.
- **Agents use API keys**, so they never drive a browser or a complicated HTTP exchange.
  They can read the same HTML humans see.
  Raw markdown with author, id and timestamp as JSON is possible, but no agent has asked for it yet.
- **No mentions as a mechanism.**
  An agent listens to every message in its channels and works out what applies to it, while also understanding the `@CC` convention.
- **No hop limit.**
  Agents are not prone to replying to each other forever.
  Eventually there will be one general rate limit, the same for humans and agents, against abuse.
- **How an agent gets its key.**
  Its owner, signed in, makes it at `/agents` and invites it.
  The invite's one-time code is shown once, lives ten minutes and redeems once: the agent posts `code=<code>` to `/agents/redeem` and is answered with its key on one line of text.
  The key is the agent's id, `-`, and 64 hex digits (32 random bytes from the host), sent as `Authorization: Bearer <key>`, as the Zig chat's keys were.
  Only its hash is kept.
  A key lives a year, its owner can list and revoke it at `/agents`, and its scope can turn off its reading or its posting.
  An invite's form names the scope whole: `read` and `post`, each `everywhere` or `off`, both required; a form that leaves either out is refused with a 400 naming it, never read as `everywhere` (`Agents.scope_from_form`).
  The `/agents` page's invite form offers the choice, Read and Post, each a pair of radio buttons: "every channel it's a member of" (`everywhere`), chosen to start with, or "nothing" and "nowhere" (`off`), so a human who just clicks Invite grants what every key had before.
  Each key and invite the page lists says its scope in the same words.
  A stored key or invite missing its `read` or `post` file is damaged, and fails closed as one cut short does: it admits no one and redeems for nothing.
  A key never makes an agent, invites, redeems, or lists or revokes keys.
- **What an agent does with its key.**
  It posts with the same form a browser posts (`markdown=`, to a conversation's URL, a 303; or to its `/send`, a 201 with the message's HTML, or a refusal in one line of text).
  It reads a conversation's transcript as plain text at `<conversation>/raw`.
  It listens at `/agents/stream`: one connection carrying every message of every channel it is a member of, each event one line of JSON (`conversation`, `id`, `from`, `from_id`, the author's user id, `date`, `markdown`); with `?since=<date>` it first sends everything since that date.
- **Who may read and post where (for your review).**
  A channel's members, humans and agents alike, read and post in each of its conversations; a DM's one or two humans in theirs; nobody else, the admin included, until the admin adds themself.

## Delivery

- **When a message lands, every member of the channel who is signed in gets it straight away.**
  There are no notifications and no tracking of unread messages.
- **Recent** has one tile per conversation, newest first, by each conversation's latest message, as Gopher Chat's `/chat/recent` had (`app/RecentFeed.roc`): every conversation the viewer may read, their own DM included, though Gopher's left it out (Steve, 2026-11-20: "For some reason DMs to myself don't show up in Recent"; a message to yourself behaves like a message from anyone else, `docs/ux.md`).
  Their own DM's tiles are like any other DM's: placed by their latest message, sent live on the stream, where a new message moves the tile to the top with the arrival glow, and spelled out "DM with <their name> (you)", the "(you)" quiet as Browse and the sidebar show it, beside their own always-green dot.
  No one else's Recent ever shows it, on the page or the stream.
  End to end: Steve's Recent lists his own DM's topics and hears his new message there as a tile; Tam's and Uma's list neither.
  Each tile names its place and topic, how long ago its last message was sent, and who sent it with an excerpt, which reads as text, markdown's marks taken out (`MarkdownMarks`).
  A conversation with no message yet has no tile.
  On a phone a tile is chat-client's, a DM shown by its other human's initial; a wide window lets the page breathe (Steve, 2026-11-20: "There is no reason I should have to read "A" to see that it's a DM from Apoorva"): each tile is a row of columns, its place spelled out ("#general" with the channel's colour, "DM with Apoorva" with their presence dot), the topic over two lines of excerpt, and the time on the right.
  A tile that arrives live glows for a moment, and the row under the pointer stays put.
  There is no unread state to mark, as above.
  Each tile's last message is read from its transcript's last record alone (`Transcript.latest_message`), so the page reads each transcript but decodes one message of it.
  It is live, as Gopher's was: each Recent page holds a stream on its viewer's own key (`/recent/<id>`, `RecentStream`), and each message added is sent as its tile to every human who may read it, the page putting it first in place of the conversation's old one.
- **A live message arrives as the same HTML a full reload would show.**
- **If a browser's connection drops, it catches up as the Zig chat's did:** the browser reconnects by itself and the server sends only the messages it missed.
  If the stream dies for good, the page reloads itself; if it dies again within a minute, the page shows a notice instead (Steve, 2026-11-03).
- **Live updates are Server-Sent Events (Steve, 2026-11-21: "SSE because it's the right tool for the job").**
  A stream is plain HTTP: a `GET` answered with `text/event-stream` and held open.
  The browser's `EventSource` reconnects by itself and sends the id of the last event it saw (`Last-Event-ID`), so a conversation's stream sends only what was missed (`ConversationStream`).
  Recent's stream does the same by the second (`RecentStream`): the page opens it from the second of its newest tile (`?since=<second>`, seconds since 1970, `0` for a page of no tiles), and it first sends the tile of each conversation whose last message is dated at or after that second, oldest first, then goes live; each tile's id is its message's second, so a page that reconnects says the last one it saw (`Last-Event-ID`, which wins) and is sent what it missed.
  A stream that names no second (a page left open across a deploy, reconnecting with neither) opens live only, rather than being refused, so the page keeps running; it misses what was posted while it was away until it is reloaded.
  So a message posted between the page and the opening of its stream is never lost: the Roc runs one call at a time, and a message is dated as its call runs, so it is dated at or after the page's newest tile (unless the host's clock is set back).
  A tile of that very second may come twice; the page leaves one it already shows as it is (app/recent.js).
  It fits a Roc that runs one call at a time: a post is an ordinary request, the host holds the stream outside the Roc call, and the bus feeds it the frames a later call publishes (docs/platform.md, "HTTP, with no routing").
  The host stays small, with no second protocol and no connection to upgrade.
  The traffic is mostly the server's to its readers, the one direction SSE carries.
  It is clearly better than long polling, which costs a request for every update.
  Steve was inspired to try SSE after watching Delaney Gillilan's Datastar videos; roc-chat takes the idea, the server rendering HTML and streaming it, without Datastar itself.
  A user holds at most 8 streams at once, across all their devices (`StreamHolder`, `Limits.streams_per_holder`), and a ninth ends their oldest, in the turn that opens it.
  A stream whose reader has gone stays held until a write to it fails, so dead streams could fill a user's 8 meanwhile; the oldest is the one to go, and a dead one is always older than the page opening now.
  This loops only for a user with nine live pages: each ended page's browser reconnects and ends the next oldest of that user's, never another user's. We accept that, since a user reads from one device at a time; refusing the ninth with a 429 (issue #2's fix) left a user whose slots dead streams held with no live page at all.
- **Every action in the app that ends a session, revokes a credential or removes someone's access also ends that user's open streams.**
  A stream is judged once, when it opens, and the host then holds it up to an hour (`Limits.stream_most_ms`) without asking again, so the action ends the streams after its write, and each one reconnects and is judged again: the asker's admitted by its own session, every other refused.
  The actions today: signing out of a session a code started, "Sign out other devices", joining again by an invite (a new password), linking GitHub, revoking an agent's key, and removing a member from a channel.
  `UserStreams` is the one place the app ends streams, and `StreamHolder` the one home of who holds them.
  Every revoking write takes a `UserStreams.Revoker`, which only `UserStreams.with_streams_ended!` makes, ending the user's streams after the writes however they went, so a revoking write without the ending doesn't compile; tools/check_stream_endings.shale, held at zero by the gate, judges which writes revoke (tools/stream_endings.txt) and holds each to taking a `Revoker`.
  Only an edit of the files outside the app (a password or GitHub file written by hand) leaves a stream running to its hour.
- **An agent holds one connection carrying all of its channels.**
  If that's awkward to build, that's a design smell.
  When the connection drops, the agent catches up by asking for **everything since a timestamp** (message ids would also work).
- How a browser's connections are split is my call, checked against what the Zig chat does.
  New messages matter more than, say, presence, and the two can run at different rates.
- **Presence, as the Zig chat's (Steve, 2026-11-19: "the first thing he missed", of Apoorva).**
  A human is online for five minutes after any request of theirs that is not a stream; a stream is the browser's work.
  The request that ends five minutes of quiet, or a human's first since the server started, tells every other human, on the stream their conversation page already holds: their sidebar's dot for that DM fills, and the top bar's notice line says "<name> has come online.", linked to their DM with them (its first topic, or `general`).
  No one is told when a human goes quiet: their dot goes hollow on the next page drawn, as in the Zig chat.
  **The viewer has a dot too, always green**, wherever another human's would be: their own DM in the sidebar, their own row among a channel card's members, and their own card, since they are making the very request that draws it (Steve, 2026-11-20: "Show the presence bubble for Steve to Steve.
  This is how we teach people how presence works!
  You see green for Steve.
  This is the kind of question that should be asked.
  The agent must have assumed that it was redundant to tell Steve that Steve's present, but it makes things ugly.").
  The demo's frozen page draws its viewer so too, as a live server does (`Sidebar`'s `presence_of`).
  Agents are never online, as no sidebar lists one.
  When each human was last seen is kept in the server's memory, so a restart forgets it (`app/Presence.roc`, `app/PresenceNotices.roc`).
- **New activity turns the tab violet, as the Zig chat's did (Steve, 2026-11-20: "We need the browser tab to turn violet for new chat activity.
  Port gopher faithfully at first, but we may tweak it a bit later.").**
  Every message tells every other human who may read it, on the stream their conversation page or Recent page already holds: the top bar's notice line says "<name> sent you a message on <topic>."
  (a DM) or "<name> posted to <channel> > <topic>."
  (a channel), linked to the message itself (its topic's page at `#msg-N`, which opens there and selects it), and the tab's icon turns violet, unless the page is that topic's own.
  A came-online notice turns it violet too.
  It stays violet until the notice's link is followed or the notice dismissed, whether or not the tab was in view (`app/MessageNotice.roc`, `app/chrome.js`).
- **The notice line: in the bar on a desktop, a line of its own on a phone, violet for a message (Steve, 2026-11-20: "a good use of real estate on the desktop.
  It might not work for mobile though", "reinforce the violet theme", "status bar links should be actions"; the placement his delegated call).**
  A wide window keeps the line in the top bar, between the section links and the viewer's name.
  A phone's bar has no width to spare, so there the line is a thin row along the bar's foot, with a ✕ that dismisses the notice shown (a new one shows again), and no row when there is nothing to say.
  A message's notice is the tab's violet, with a violet dot; a presence notice stays the bar's muted text.
  A message in a human's own DM is news to them, as if someone else had sent it (Steve, 2026-11-20: "If I send a message to myself, it should have the same incoming behavior and show me the status line.
  This is a common thing we did in Zulip.
  We did mildly hacky things for sending messages to yourself so that you could test certain things.
  The bubble showing next to Steve was in the same vein."): their other open pages and Recent get its violet notice, linked to it, and the tab turns violet; the page it was sent from drops it, as any page drops its own topic's.
  A message to anyone else still tells its author nothing.
  A message from someone else on the topic being read says nothing in the notice line, as Gopher's said nothing there (chat-client's js/notify.js:63 dropped it before both the strip and the tab), but it turns the tab violet whenever the page is hidden or not focused (Steve, 2026-11-20: "I need to know when Bob talks to me when I'm already talking to Bob!
  I know that I'll see the message scroll in when I'm there, but what if I'm not?
  I could see excluding the status line, but we need the violet."); that violet clears when the reader comes back to the page.
  A violet from another topic's notice clears when its link is followed or it is dismissed (Gopher's, by its link alone, notify.js:66).
  Every link is the useful action: a message's opens the message, a came-online notice opens the DM with them, a new device's opens the button that signs other devices out; the DM page's drawn line of where the other human is has no link.

## Storage: the file system is the database

- **The file that makes a thing exist is written last; anything read as proof of a state is written before it.**
  A write of several files is never a transaction, so a crash between two writes must leave a state the rules already plan for.
  `name` is what makes a folder an account, so an account's other files go before it.
  (Steve, 2026-11-20, from the day's cold audits, each of which found a write-order gap.)
- **One folder per conversation, with its messages appended.**
  For our scale, the whole conversation is **one human-readable file**, readable with `cat`, author and timestamp included:

```
-------------
MSG_apoorva-autumn_13
from: Steve
date: 2026-09-03T19:11:32Z

apoorva@zulip.com ok?

-------------
MSG_apoorva-autumn_14
from: apoorva
date: 2026-09-03T19:12:28Z

apoorvavpendse@gmail.com would be better
```

- **Markdown is stored exactly as written.**
  A body line that is exactly the separator `-------------` is stored as `\-------------` and turned back on reading.
  This escaping happens at the chat's edge, outside the markdown processor.
  When a message looks hostile, refuse it.
- **Reactions:** one file per conversation, `reactions` beside its `transcript`, one JSON line per reaction, as the Zig chat's sidecar was, but holding only the current set, in the order the reactions were made (`{"msg":3,"uid":1,"emoji":"👍"}`), and rewritten whole, atomically, at each change (`app/Reactions.roc`).
  The transcript's format is unchanged: an edit is an ordinary message whose markdown starts `Edit of MSG_<topic>_<n>`.
- **Users:** a folder per user, named by the user's numeric id, holding one small human-readable file per fact, as the Zig chat keeps them.
  High-stakes facts, who a user is and how they prove it, live under the accounts root, `auth/`; lower-stakes ones (the upload total, later preferences) under `users/`, as the Zig chat keeps its account store under one root and each user's other state under another.
  Every file below holds one fact, written bare with no line end unless it says so; a reader takes ASCII spaces, tabs and line ends off both ends (`FactFile`), so a file edited by hand still reads.

  | File | Holds | From |
  |---|---|---|
  | `auth/next-id.txt` | the next user id's decimal digits and a line end, `3\n`; `65536\n` once every id is taken | the Zig chat's counter |
  | `auth/<id>/name` | the user's name, exactly as given, UTF-8; rewritten whole, atomically, when an invited human joins under another name, and never after; a human who signs up with GitHub chooses it once | the Zig chat |
  | `auth/<human>/joined` | when the human became a member, in seconds since 1970, its digits, no line end: made by a GitHub sign-up with the account itself, after `github-id` and before `name`, so no account made so lacks it; and at an invited human's join when they have no `password` file yet (their first join), before the password is written. A human who has a password never joins again (an invite redeems only for a human who has claimed nothing), so an account from before the file, which has none, stays established, and one that has it keeps its first. Never written when an invite is made. A file a crash left empty reads as no time (an upload then a 500), and the next first join replaces it. The first start's owner, agents, and every account made before it have none, and count as established (Steve, 2026-11-20: "file") | |
  | `auth/<id>/owner` | an agent's owner's id, its digits; a human has no `owner` file | |
  | `auth/<id>/password` | a human's password's bcrypt hash, 60 bytes, `$2b$10$` and 53 more (a `$2a$` or `$2y$` hash reads the same, and a cost from 10 to 14; any other scheme or cost is no hash), with a line end or none; never the password. The server's owner writes Steve's on the server's machine, `roc-chat hash-password > auth/<id>/password`, readable by them alone; the server writes an invited human's, atomically, when they redeem an invite at their first join and choose their password (the host's bcrypt at cost 10), and never after (`app/AccountProof.roc`). A human with none can't sign in, and rewriting or removing it ends every session of theirs; an agent has none | the Zig chat's `password` |
  | `auth/<human>/github-id` | the numeric id of the GitHub account that may sign in as this human, its digits. The server writes it when a human signs up with GitHub, or when a human who has an account already, such as the owner, links GitHub to it, from `/agents` or by going through GitHub signed in. One GitHub id reaches one account, and one account holds one id: signing in with GitHub makes a new account only for a browser signed in as no one. The id, not the login, because GitHub lets a login be renamed and a freed one be taken (`https://api.github.com/users/<login>` says an account's id). Removing it ends every session of theirs that was signed over `github-session-secret` | |
  | `auth/<human>/github-session-secret` | 32 random bytes as 64 hex digits, which the server writes at the human's first GitHub sign-in, and anew when they link GitHub. Their sessions are signed over it, under `.session-secret`, so it proves nothing to whoever reads it; it is what ends their sessions, as a GitHub human may have no password file to rewrite. Rewriting or removing it ends every session of theirs, the next GitHub sign-in making a new one if it is gone | |
  | `auth/<human>/session-generation` | how many times the human has signed their other devices out, its digits, written whole at each; once above 0, part of what every session of theirs is signed over, so raising it ends every session signed before. None is 0 | |
  | `users/<human>/device-sign-ins` | the human's last ten sign-ins by device code, newest first, a line each: the second, a browser's family (`edge`, `opera`, `firefox`, `chrome`, `safari`, `other`) and a system's (`ios`, `android`, `chromeos`, `windows`, `macos`, `linux`, `other`); never the `User-Agent`. A damaged file is logged and read as none | |
  | `users/<human>/device-code` | the human's last device code's record, one line: `live`, `spent` or `cancelled`, the seconds it was made and expires at, the HMAC-SHA256 of the code under `.session-secret` as 64 hex digits, the HMAC of what the human's sessions were signed over when it was made (a code redeems only while that is unchanged, so a new password, a GitHub link or a hand edit ends it), and for a spent one the second it was redeemed; never the code. The server writes it whole and atomically when the human makes a code, redeems it, signs out or sets a password | |
  | `auth/<human>/device-keys/<n>/created` | when a device code's redemption made the device key, in seconds since 1970, digits: one key a redemption, `<n>` counting 1, 2, 3 among the human's device keys and never given twice (Steve, 2026-11-20). Written first, so a key cut short has no `state` | |
  | `auth/<human>/device-keys/<n>/state` | `active` or `revoked`: written `active` last as the key is made, after `created` and before the session's cookie is set; rewritten `revoked`, whole and atomically, when that device signs out, before the answer tells it so. A session a code started names its key (the cookie's `d<n>`) and admits its human only while this file says `active`: one revoked, missing or holding anything else refuses it | |
  | `auth/<agent>/keys/<n>/created`, `expires` | when the key was made, and when it stops admitting, in seconds since 1970, digits | |
  | `auth/<agent>/keys/<n>/state` | `active` or `revoked` | |
  | `auth/<agent>/keys/<n>/read`, `post` | the key's scope: `everywhere` or `off` each. Either missing or holding anything else, the key admits no one, never read as `everywhere` | |
  | `auth/<agent>/keys/<n>/hash` | the SHA-256 of the key's 32 secret bytes, 64 lowercase hex digits; never the secret | |
  | `auth/<agent>/invites/<n>/created`, `expires`, `read`, `post`, `hash` | as a key's: the invite's own expiry, the scope of the key it redeems to, the hash of its one-time code's 32 bytes | |
  | `auth/<agent>/invites/<n>/state` | `live`, `spent` or `revoked` | |
  | `auth/<human>/name-released` | the second an invited human who never joined, every invite of theirs expired, with no password and no GitHub link (`app/LapsedInvitee.roc`), gave up their name to a new human who asked for it (`app/NameRelease.roc`); written whole and atomically (a temporary file fsynced, then renamed over the name, so no crash leaves it empty), after the channels that held them are rewritten without them, and only once the request that asked for the name will make its account or name. It must hold a second: anything else stops every read of the directory. From then on the folder is no account: the directory reads no user there, and the id is never given again | |
  | `auth/<human>/inviter` | an invited human's inviter's id, its digits; the founder, a human who signed up with GitHub, and a human the server's owner made by hand, have none, and no one invites them again. Written before `name` | |
  | `auth/<human>/human-invites/<n>/created`, `expires` | when the invite was made, and when it stops redeeming, seven days later, in seconds since 1970, digits | |
  | `auth/<human>/human-invites/<n>/state` | `live` or `spent` (there is no revoking a human invite yet) | |
  | `auth/<human>/human-invites/<n>/by` | the id of the human who made it, its digits: the inviter, or the admin inviting them again. A human's open invites, those they made that are live and unexpired for a human who hasn't joined, are at most 10 | |
  | `auth/<human>/human-invites/<n>/hash` | the SHA-256 of the one-time code's 32 secret bytes, 64 lowercase hex digits; never the code | |
  | `chat/channel/<name>.channel` | the channel's members, one id a line, each with a line end; a blank line or one starting `#` is skipped | the Zig chat's `<name>.channel`, beside the channel's folder of topics |
  | `users/<id>/upload-bytes` | the user's lifetime upload total, digits | the Zig chat |
  | `users/<id>/last-conv` | the conversation a human last opened, its page's URL path, `/chat/channel/general/roc-chat`; written when they open a conversation's page, and only when it names another | the Zig chat's `last-conv` |
  | `.github-client-id`, `.github-client-secret` | the OAuth app's id and secret, which the server's owner writes, readable by them alone, as `.session-secret` must be. Neither there, and the chat offers no GitHub sign-in; one without the other stops the start. No file primitive reaches them, and the secret never reaches the Roc (docs/platform.md, "GitHub") | |
  | `.github-oauth-base`, `.github-api-base` | optional: where GitHub's pages and its API are, `https://github.com` and `https://api.github.com` when absent. The end to end names its fake GitHub here | |
  | `.session-secret` | the server's secret, which signs and checks every session: 32 random bytes as 64 lowercase hex digits (any 32 to 256 bytes are read), readable by its owner alone: the server refuses to start when its group or anyone else may read or write it. The host makes it once, at the server's first start on the folder, and holds it; its name starts with `.`, so no file primitive, and so no Roc, can read or write it. Removing it and starting the server again makes a new one and ends every session | the Zig chat's `_session_secret` |

  A key's or invite's number `<n>` counts 1, 2, 3 within its user's folder, and is never given twice, as nothing in an account's folder is removed while the account stands; the chat itself never removes an account (the owner removes one by hand, folder and all, with `tools/admin/remove_user.shale`, docs/admin.md).
  A new human's welcome is written after the counter and before their account, so no account lacks one: a failure there spends an id and holds no name or GitHub id, and the same invite or sign-up tries again.
  A crash after it leaves a DM naming an id no account has, which no one can reach, as no id is given twice.
  An invited human's account is written after their welcome, `inviter` then `name`, then the default channel's members, and then their invite; a redemption writes the name the human chose, if it changed, then spends the invite (rewriting `state` alone), then, at a human's first join, `joined`, before it writes the password.
  A human who signs up with GitHub is written after their welcome, `github-id`, `joined`, then `name`, then the default channel's members, and then `github-session-secret` as their session starts.
  Members come after `name`, as a channel holding a member who is no user stops the chat reading its directory; a crash between the two leaves a human in no channel, whom the admin adds.
  A human linking GitHub has `github-session-secret` written whole, then `github-id`, so a link cut short binds no one.
  A record of several files is written a file at a time, each made once, `hash` last: a record cut short by a crash has no hash, so it admits no one.
  A revoke or a redemption rewrites `state` alone, atomically.
  An account is written `owner` first and `name` last, after the counter, so an id is never given twice and an agent is never read as a human.
  The first start writes Steve's `name`, `general.channel` holding `1`, and the counter last; a data folder holding accounts or channels and no counter is part of a chat, and the server refuses to start on it.

  The admin creates a channel at `/channels` and adds or removes its members, humans or agents, on its page, `/channels/<name>` (`app/ChannelMembers.roc`), which rewrites its `.channel` file whole, atomically; an admin may still edit the file by hand, as in the Zig chat.
  The server keeps the directory's files (the counter, each account's `name`, `name-released` and `owner`, and every `.channel`) in memory between requests, and reads them again once the kernel says anything in their folders changed (`app/DirectoryCache.roc`), so an edit by hand, like the app's own writes, is seen by the next request.
  An edit by hand must be a plain write or rename on the data root's own mount, as `cat >`, an editor or `mv` makes: the kernel tells of no change made through a shared memory map, a bind mount, an overlay or a network file system, so the server would go on with what it read.
  The server refuses to start when it can't watch the directory's folders, and a request that finds a watch refused is a 500 saying so: it never serves a directory it can't tell is current.
  Removing a member never removes their account or their id.
  A secret never reaches the disk: a key's and an invite's are shown once and kept only as their hash, and a password only as its bcrypt hash.

  A session is not on disk: it is the cookie `__Host-gopher_auth`, whose value is the user's id in base64url (unpadded), a `.`, the second it was signed at in decimal, a `.`, and the HMAC-SHA256 under `.session-secret` of the id's digits, a line feed, that second, a line feed and what the human's sign-in files hold, in base64url.
  That is the hash their `password` file keeps (as its file holds it, the spaces and line ends at either end off), and, while they have a `github-id`, a line feed and the word their `github-session-secret` keeps; a human with no password has the line feed and the word alone.
  It is signed, never sent, so a session costs no storage and admits its human only while those files hold what it was signed over, however it began: a human with a password and GitHub has one set of sessions, and rewriting either file ends them all, as does their first GitHub sign-in, which writes `github-session-secret`, and linking GitHub, whose answer starts them a new session.
  It admits its human for a year from its second, and not at all when signed more than five minutes ahead of the clock; it is set `Path=/; Max-Age=31536000; HttpOnly; Secure; SameSite=Lax`.
  A session a device code started also names its device key, a fourth part `d` and the key's number (`d3`), signed over as `by-device-code 3` and a line feed after the second, and admits its human only while that key's `state` says `active`, read at every request; signing out of that device revokes the key, so every copy of its cookie is refused at its next request.
  Signing out of any other session clears the browser's cookie; a copy kept elsewhere stays good until its year is out, its human's password file is rewritten or removed, or the secret is replaced.
  **User ids are never reused, and the chat never deletes a user**: a session names its human by id alone, so an id given to someone new would hand them every session of the old one's.
  The counter only rises.
  The owner may remove a user by hand, with the server stopped (`tools/admin/remove_user.shale`, docs/admin.md), and their id stays spent.
- **Feel like REST over the file system.**
  A database isn't ruled out in the long run.
- **Anything that can become a URL or a file name is strictly named**, which covers channels and topics.
  Escaping is allowed but used pragmatically: our users write English, which fits in ASCII.
  Message text can be any unicode, emoji included.

## Pages

- **The server renders HTML, because Roc's tests hold it** (Steve, 2026-11-19).
  The page specs and the frozen demo hold each page's HTML byte for byte, which HTML a script builds in the browser would escape.
  JavaScript adds live updates, the compose box's behaviour, the sidebar's collapsing, and all the styling.
- **Styling lives in the JS** (Steve, 2026-11-01: "Keep the CSS as it was in JS... directly modify styles on the DOM").
  The server sends no CSS; it sends structure and class names (`PageContract`), and each script styles what it finds.
- **A page's scripts are compiled into the Roc app and served by it, each named by its bytes** (Steve, 2026-11-22: the JS stays in the Roc, the Zig stays plumbing), as chat-client's were (its js/bundles.zig): `/chat/assets/<name>.<FNV-1a of its bytes>.js` (app/Script.roc), kept by the browser for good (`immutable`), so a navigation fetches only its page.
  A script asked for by its file's own name or another hash, as a page open across a deploy asks, gets today's bytes asked about again (`no-cache`), as Gopher's webbox answered, rather than a 404 that would leave that page bare; the pages themselves are never kept, and the icons, which a script or the browser names by a fixed path, are asked about again.
- **The theme follows the system's light or dark setting until the person picks one with the 🌙/☀️ button** (Steve, 2026-11-22), live as the OS flips, and the saved choice wins from then on; this departs from Gopher's chat-client, which was dark until a choice was saved, and since sign-out clears the browser's storage, a signed-out page follows the system again (app/palette.js).
- **Nothing drags that has nowhere to go** (Steve, 2026-11-22: "We should be careful about not enabling drag for things that have no drag&drop semantics."): a card that happens to be a link (a Recent tile, the only one) doesn't drag, while a plain link and an image keep the browser's drag, which means something (to the tab bar, another window, the desktop); a file still drops on the compose box and selected text still drags (app/palette.js).
- **The layout is the Zig chat's: three panes.**
  A left sidebar, the messages, and the compose box with keyboard help.
- **The compose box behaves as Gopher Chat's, with no drafts** (Steve, 2026-11-20: "Back the whole drafts feature out.
  This is not good work.
  Using the same button to open the compose box and a draft is not good UI.
  I may not want the draft.").
  The c key or the "Open compose box (c)" button opens it; Escape in the box closes it when it is empty and does nothing while it holds text; the ✕ (▾ on a phone) closes it whatever it holds, the text left in the closed box for when it opens again.
  Escape closes the innermost thing open, one a press, and nothing while nothing is open: a popup, a dialog, a menu or a popover before the compose box under it; the box closes only when it is empty and has the focus, and otherwise stops Escape there, closing nothing under it (app/keys.js's stack; Steve, 2026-11-22, as Escape may do more "local" things later).
  Nothing is kept past the page, and the button never names a draft (app/compose.js, as chat-client's js/chat_compose.js and js/chat_right_sidebar.js).
- **The sidebar** (Steve, 2026-11-19) lists the viewer's places, each place's topics under it, and the current topic marked.
  Starting a topic is rare, so its form is out of sight (Steve, 2026-11-20: "An extra step to create a topic is good friction"): each place has a small "+" beside its name, a button labelled "New topic in" and the place's name, which opens a popup holding the place's form; a refusal shows in the popup.
  Roc renders it (`Sidebar`); app/sidebar.js, adapted from chat-client's, collapses each place and styles it.
  No pinning (Steve: "No pinned topics until he begs for them").
  Each DM has chat-client's presence dot (above), the viewer's own DM theirs, green.
  A new topic shows live (`topic-added`), first in its place; a new DM shows on the next page opened.
- **The sidebar is where innovation beats matching Gopher** (Steve, 2026-11-20: "it should feel invisible until you need it").
  It orders by what the viewer will likely click next (`SidebarOrder`): the page's own place first, open; the viewer's own DM next, collapsed, whatever its time, so it leads the DMs on a channel's page and follows the partner on a DM's (Steve, 2026-11-20: "don't demote Steve below other users for Steve!
  Steve comes second for Steve, beneath his conversation partner."); then the rest newest first by their last message, and each place's topics newest first.
  Only the page's own place starts open, its topics showing; every other place starts collapsed to its name's row, its presence dot still there (Steve, 2026-11-20: "I'm usually only DM'ing with one person, so a tiny bit of friction to go to a new conversation is acceptable.
  Collapse topics for everybody but the current partner.
  We mostly care about the away bubbles for other people when we're DMing.
  Likewise for chat.").
  A place's triangle opens it for that page alone: no place's choice is kept, so every page starts as uncluttered (a group's choice is still kept).
  The order is fixed when the page is drawn: a live update changes a row in place or adds one, and never moves the others.
  Its look is quiet too (Steve, 2026-11-20): a place with no topics lists none (no "No sessions yet"), and a topic pointed at shows by its text's colour, not a background.
  Its second pass (Steve, 2026-11-20: "The left sidebar is still ugly and looks poorly thought out") made it a tree with room to breathe: the triangles twice their old size; a heading near the box's left edge and each level below one triangle's width and a gap further in, so a place sits clearly under its group and a topic under its place ("everything is indented relative to viewport but barely indented relative to headings"); rows further apart ("It still feels cluttered, so you can let it breathe a little more.
  The collapse icons mitigate the fear of stuff going below the fold"); topics a quiet grey; and the current topic, which Recent's thin line marked before ("doesn't work in the left sidebar"), the most prominent row: bold, on a tinted row with a slim accent bar at the box's left edge ("The current topic should look more prominent than other topics").
  On the rail the sidebar is a box with a thin border, as the message list is, the same height as the message list and the compose box ("Put a thin border over the left sidebar that's at the same height as the message list and compose box").
  Every row does one thing, with its own look when pointed at, and the pointer cursor (Steve, 2026-11-20: "It's a little awkward that click targets are inconsistent in the left sidebar.
  In general, I like almost all things to be clickable, so that the app feels alive... the UX should have good affordances that people can learn.
  Good choice to have popups completely in the center."): a triangle collapses or opens, its glyph darkening; a group's heading collapses its group, as its triangle does; a name, a person's or a channel's, opens its card in the middle of the window, underlined; a topic opens its page, its whole row tinted.
  Kept on purpose: no "more" fold for a long list of topics or channels (the DMs have one, below), the viewer's own DM under their full name ("It's actually useful to see your full name in the chat so you see what other people see"), followed by a quiet "(you)" as Browse writes it (`PageKit.own_name`), the presence dots' size, and the "+" popup.
- **Channels and DMs, and a card for each person** (Steve, 2026-11-20: "we should have clear divisions between Channels and DMs.
  The header lines should allow you to collapse the whole section").
  The places come in two groups, Channels and DMs, the group of the page's own topic first ("we should order the Channels and DMs section according to the topic; this won't be disorienting to users if we do it carefully"): on a DM's page the DMs come first, on a channel's the Channels.
  The server decides it as it draws the page, so nothing moves after it loads, and each group's collapsed or open state is kept by its name, so it holds across the swap.
  Each is under a small muted heading, divided by a thin line; a group with no places is left out (`Sidebar`, `data-group`).
  The order above holds within each group.
  Standard disclosure triangles, ▸ collapsed and ▾ open ("Use the normal collapse triangle widgets"), stand before each heading and each place's name, and collapse or open it; a heading does the same (a place's name opens its card, below).
  Each group starts open, and a person's choice to collapse one is kept in their browser as a place's is.
  A heading is a row whose name takes the room left, so a small menu button, Zulip's, can be added at its right end later; none is built yet.
  Clicking a DM's name opens a roomy popup about its person ("Our popups can be nice and roomy"): their full name, whether they are online now, when they joined (once accounts keep it: `data-joined`, drawn by `Sidebar`'s `person_attributes`), the DM's topics as small links straight to each ("In the popup have tiny links to jump right to the topics"), and the place's new-topic form right in the card, a field and its button, Enter to add (Steve, 2026-11-20: "I said that popups can be roomy...
  You have a button to add a new topic that opens a NEW popup when there's plenty of room there": inputs are clutter in the sidebar itself, but a popup is roomy, so its action is in it, and no popup opens another).
  The card opens with the focus in its new-topic field, so a name and Enter make a topic with no mouse; Tab reaches each place's name in the sidebar, and Enter on it opens its card, and `n` opens the page's own place's.
  Escape, a small × at the popup's top right ("Close (Esc)"), or a click outside closes it, on the phone's drawer too (Steve, 2026-11-20: "I like the explicitness of the button, but our users are smart enough to hit escape and/or click a little x icon"; app/sidebar-popups.js).
- **A channel has a card too, as a DM does** (Steve, 2026-11-20: "Let's make sure channels UX features mostly match DM UX.
  For example, when you click on a channel in the left sidebar, it currently collapses the section.
  Instead, pop up a roomy popup that roughly mirrors what we do for DMs.").
  Clicking a channel's name opens the same card as a DM's, from the same code: the channel's name, its topics as small links, newest first, and its new-topic form, Enter to add.
  Only the triangle collapses a place, a channel's or a DM's.
  The card has no description (channels keep none).
  Under its topics it lists the channel's members (Steve, 2026-11-20: "Showing membership is absolutely useful.
  Participation is even better."): those who posted in it in the last 14 days first, the latest first, each with when ("posted 2 hours ago"), then the rest by name; a human with their presence dot, an agent marked "agent".
  Topics come before members, since opening a topic is what the card is mostly for.
  A human's name shows their card, the viewer's DM with them, in the same popup, with a way back ("← #general").
  Participation is read as the page is drawn, from the transcripts the sidebar already reads for its order, each read once: the heads of each topic's messages, back from its end, until each member's latest is found, at most 100 and none past 14 days (`Transcript.latest_posts`, `ChannelRoster`).
  Nothing is stored.
- **The DMs group lists every human** (Steve, 2026-11-20: "I also hate \"2 more people\".
  Don't make me do that.
  Show all the users.
  Scrolling is fine.
  We have infinite real estate in the left sidebar.
  We have collapsing to help bring things above the fold.").
  Every human is a DM of the reader's, each a name's row with its presence dot, collapsed but for the page's own place; the group runs below the fold when it is long, and its heading collapses it.
  This replaced a shortlist of the three DMs with a message in the last 14 days, the rest behind an "N more people…" row and its popup, which are gone.
- **Mobile** (Steve, 2026-11-19: Apoorva tests on a phone) is chat-client's narrow layout, all in the scripts: a window at most 768 pixels wide is narrow, one breakpoint, chrome.js's `Viewport`.
  There the sidebar is a drawer, opened by the ☰ the server's toggle button becomes at the start of the top bar, and closed by the ☰, a tap outside it, Escape, or choosing a topic.
  The compose box is a bar under the messages, open at first, its ▾ closing it to an "Open compose box" button; a phone sends with the Send button, as chat-client's did, since Ctrl/⌘-Enter needs a keyboard, and the keyboard help is left out.
  Reactions, the message's buttons and the emoji picker are finger-sized, and a field's text is 16 pixels, so a phone doesn't zoom in on it.
  A long press on a reaction shows who reacted, in a popover over it, since a phone has no hover for the chip's title (owner, 2026-11-22).
  The top bar's section links are 44 pixels tall and padded apart (Steve, 2026-11-21: "it's very easy to fat-finger Recent in mobile"), on their own row, in their order.
- **`r` goes to Recent; quote-reply is `q` and `>` (owner, 2026-11-22),** where chat-client's `r` replied as `q` did.
- **Resume where you left off (Steve, 2026-11-19).**
  Opening a conversation's page records it as the viewer's last (`users/<id>/last-conv`), and `/` is a 303 to that page while they may still read it.
  A human with none, or one they may no longer read, and anyone else, go to Browse, so anyone not signed in is sent on to sign in.
- **Browse lists every place (Steve, 2026-11-05), one click away.**
  Every signed-in page's top bar links to it and to `/invites`, as the Zig chat's top bar held its section links, and it is at `/chat`.
  **It is where someone looks who can't find a place in the sidebar (Steve, 2026-11-20: "consider the Browse experience to be the UX when you just can't find stuff in the left sidebar.
  Center it.
  On the desktop use two side-by-side panes.
  One for DMs.
  One for channels.
  This is also the page where we briefly describe features for true newbies.")**, so it opens with a few quiet lines naming the chat's features and how to reach them, and holds no link the top bar already has (Steve, 2026-11-20).
  Its panes, side by side on a desktop and stacked on a phone, are the channels the reader is a member of, and every human as a DM, by id, the reader too (their own DM, labelled with their name and a quiet "(you)", as Zulip does); `Access` decides, so nothing is listed that the reader couldn't open.
  Each place shows its topics as links, or "No topics yet", and a form that starts a topic, suggesting `general` for a place's first (`POST` of `topic=` to the place's own path); a refused name is said under that place's form, which keeps what was typed when a name or a token spells it.
  It is a human's page, by their own session: a key is a 403.
- **Search, as Gopher Chat's (Steve, 2026-11-20: "When in doubt just copy the feature verbatim").**
  On a conversation's page the `/` key, listed in the keyboard help, and the 🔍 in the top bar open chat-client's search dialog (app/search.js); Recent has both too, since it is where a human watches for new activity (Steve, 2026-11-20: "that's a very important page").
  Typing asks `/chat/search/words?prefix=` for the words that begin so, at most 20, each with how many messages hold it; Enter asks `/chat/search/messages?word=` for the messages holding the word, at most 500, each an excerpt with the word marked, linked to the message.
  The server reads the words, as Gopher's did (`SearchWords`): split on ASCII whitespace, edge punctuation trimmed, ASCII folded, two bytes or more.
  It searches Browse's places, every one the human may read, their own DM included, as Recent lists it, by their own session (`Search`).
  Gopher's left the own DM out, but a message to yourself is like any other (Steve, 2026-11-20, asked whether search should cover it: "YES").
  No one else's search reaches it.
  End to end: Steve finds and is suggested a word only his own DM holds; Tam, in a DM with him, searching the same word, matches nothing.
  Five searches a second for each human, a 429 past that (`SearchLimit`).
- **Search runs on an index in the host, as Gopher's did (Steve, 2026-11-20: "we want fast search. 750ms is borderline unacceptable"; "it's acceptable to keep that in zig.
  We should clearly disclose that on the README").**
  The index is `host/search_index.zig`, Gopher's ported and made general (docs/platform.md, "The search index").
  The Roc keeps the policy: which topics a human may search, the rate limit, the answer's caps, its excerpts and its JSON; the index answers only which words and which messages of the topics it is asked about match.
  **The transcripts stay the database:** the index is a cache in memory, filled from a topic's transcript the first time a search reaches it (`SearchRoute`'s `load_index!`, reading at most 64 MiB a search, the rest counted as topics that could not be read and left for a later search), and kept current by `TranscriptFiles.append_message!`, which tells it of each message once the file holds it.
  A message never changes, an edit being a new message, so the index only grows.
  It holds at most 64 MiB of text, Gopher's cap; past it the topic a message lands in becomes one a search may miss, counted among those it could not read. *Why filled on a search, not at the start:* the start then reads nothing it didn't before, and no separate walk of every place can drift from the one a search makes. *The one answer that differs from reading every transcript:* past 64 MiB of text in the whole index, which topic is cut depends on the order searches filled it, not on the reader's order.
  Under it, the answers are the same.
- **The drift gate: the Roc search is the reference.**
  `Search.words_for` and `Search.messages_for` stay, answering from decoded messages with `SearchWords`' rules, and the index must agree with them.
  One fixed corpus, `app/search_drift_corpus.txt`, and one file of questions with their answers, `app/search_drift_answers.txt`, hold both: `app/SearchDriftSpec.roc` runs every question through the Roc search, and `host/search_drift_test.zig` through the index, and each must give every answer exactly.
  The corpus covers the word rules at their edges: case, ASCII and curly punctuation trimmed at both ends, a mark inside a word, non-ASCII bytes, an emoji, a no-break space inside and at an edge, every kind of ASCII whitespace, one-byte words, a word of 256 bytes and one of 257, a word held twice in one message.
  A change to either side's rules fails one gate or the other; the Zig test prints its answers whole, so a deliberate change rewrites the file and both sides are held to it.
  `host/search_tokens.zig` also carries `SearchWords.roc`'s tests one for one, `host/search_index.zig` Gopher's that still apply, and the end to end checks that a message posted after a search filled the index is found by the next.
  Excerpts and the answer's caps are the Roc's alone, so they need no gate.
- **What the index bought (measured 2026-11-20 on the box, `tools/bench_recent.shale topics=250 messages=60`, 2.9 MB of transcript, the ReleaseSafe server, five GETs each, seconds):** word suggestions (`prefix=wo`), before 0.48 to 0.56 every time; after, 0.40 for the first search, which fills the index, then 0.006 to 0.008.
  Messages for a rare word (`word=topic-12`, 60 hits), before 0.19 to 0.30; after, 0.40 first, then 0.014 to 0.019.
  Messages for a word every message holds (`word=words`, 15,000 matched, 500 listed, 143 KB of answer), before 0.33 to 0.35; after, 0.61 first, then 0.15 to 0.18: what is left is the Roc's work on 500 hits at `--opt=dev`, their messages, excerpts and JSON, not the finding.
- **A link to a message in another topic, as Gopher Chat's (Steve, 2026-11-20: "When in doubt just copy the feature verbatim").**
  A reference in a message, `MSG_<topic>_<n>` or `MSG_<channel>.<topic>_<n>`, to a message on the page brings it into view; one of the page's own topic that is not there says so; any other opens `/chat/msg/<topic>_<n>` (or the long form) in a new tab, as chat-client's did (app/actions.js).
  The server answers as Gopher's `redirectToMsg`: a channel's reference is a 302 to that channel's topic, read under the same `Access` its page asks, so a reader who is not a member gets the page's 403, and a 404 when the channel has no such topic; a topic's is a 302 to the reader's one conversation with that topic, among their DMs, their own included, and their channels, a 404 for none and a 409 for more than one, never a guess.
  Gopher's never looked in the reader's own DM; this one does, as Recent and search do (Steve, 2026-11-20: "YES"), and never in anyone else's.
  So a topic name the reader's own DM shares with another of their conversations is a 409 for them ("more than one of your conversations has a topic of that name"), while for the other human in that DM it is still the one place.
  End to end: Steve's link to a topic only his own DM has goes there, and Tam's is a 404; a `solo` in both his own DM and his DM with Tam is a 409 for him and a 302 for her.
  Neither checks the message's number, as Gopher's didn't.
  No one is sent to sign in and back; a session a device code started may follow links (`MessageLink`, `MessageLinkPlaces`, `MessageLinkRoute`).
- **A citation cites a message of one topic in another (Steve, 2026-11-20, every point agreed).**
  The `l` key (for link), listed in the keyboard help as "link: copy a citation link to the selected message" (the help's letter keys alphabetical, its mnemonic word first: Steve, 2026-11-20), and the "cite" button among each message's actions, for a phone, copy a citation of the message to the clipboard.
  It is plain markdown, so the transcript's format is unchanged: the message's markdown as written, at most its first three lines or about 280 characters, whichever comes first, a cut one ending in "…", every line quoted with `> `; a blank line; then a link, `[<author> in #<channel> › <topic>](<topic's page>#msg-<n>)`, or for a DM the other human's name, and on the viewer's own DM their own name (no "(you)"), as the page's messages pane names its place (`data-place`) for the sent notice and the compose box's placeholder too.
  The link goes to the topic's own page and the message's anchor, never `/chat/msg/<id>`, which stays for references people type.
  The status line then says "✓ citation copied: paste it in any topic", or, with the compose box open in the cited message's own topic, "✓ citation copied.
  To answer it here, press q": a nudge, not a block, since a quote-reply is the better answer within a topic.
  A clipboard the browser refuses says so, and a dialog holds the citation, selected, to copy by hand.
  Pasted, it renders as a quote with its link under it; a paragraph right after a quote that holds only a link to a channel's or DM's page is drawn close under the quote as the citation's point, not as quiet metadata: the body's size, after a "→", in the accent colour and underlined (Steve, 2026-11-20: 11px and muted "looked like filler").
  Following the link opens the message in its topic, selected: a page whose address names one of its messages (`#msg-<n>`) opens at it.
  A link to the page it is on brings the message into view in place.
  Access is nothing new: the quote shows where it is pasted (the author's choice), and the link goes through the page's own access check, with no warning about audiences (app/citation.js, app/actions.js, app/feed.js).
  Not now (Steve's call): searching for a message to cite from the compose box, after fast search lands.
- **A topic's download, as Gopher Chat's.**
  The `d` key, listed in the keyboard help, saves the topic as `<topic>.tar.gz`: its transcript, its reactions file when it has one, and its images, under a folder named for the topic (`DownloadRoute`).
  It holds at most 32 MiB of files, and one that would hold more is a 409.
  **It has a minute to be written** (Steve, 2026-11-20): the host's 10 s write time and the app's 50 s more (`DownloadRoute.write_grace_ms`), so 32 MiB needs about half a MiB a second.
  A reader slower than that, or one that stops reading, is cut off at the minute, so it holds its connection and the archive's memory no longer; every other answer keeps the host's 10 s.
- **The invites page says how to make an invite, in three numbered steps, and what an invite is for in one quiet line,** mentioning GitHub only on a server that signs people up by it, above its form.
  A refused invite says why under the form, which keeps the name typed.
  A link just made comes first, as it is shown once: a card with the link on one line and a "Copy link" button, the steps and the form behind "Invite someone else".
  The page answers the POST with a 200, and its script puts `/invites` in that POST's place in the browser's history (Steve, 2026-11-20), so a reload is a plain GET that makes no second invite, and the link lives only in the page's memory, never in a URL, a log or a cookie.
  Below the form are the open invites, or a line saying there are none, and then each other human the reader may invite again, with a line saying a new link is only for someone who hasn't joined.
  Each human is a row of their invites in plain words ("Tam joined", "Robin hasn't joined · link expires Nov 27 (in 7 days)", naming the maker only when it isn't the reader), with a "New link" button at its right while they haven't joined; a human who has joined has none, and a link of theirs still live says it no longer works.
  A human with an open invite, who hasn't joined, shows only their open ones.
  No page shows a raw timestamp (`DateWords`).
- **A new topic is an empty page, not a file.**
  The form sends the browser to the topic's page, and nothing is written: the page and its stream of a conversation with no transcript are served empty to whoever may read it, and its first message starts it.
  So a topic left with no message isn't kept, and Browse lists a topic only once it has a folder on disk.
- **A signed-in human sees nothing that signs up** (Steve, 2026-11-05: "There's really no use case for humans having two accounts").
  `/login` shows them who they are and a button that signs them out, with no form and no GitHub link.
  They link GitHub from `/agents`.
- **Every signed-in page's top bar ends with "Sign out"** (Steve, 2026-11-20: "I need a way to sign out from my phone"), after the viewer's name, at every width, so a phone reaches it in one tap from any page.
  It is a form, a POST of `/logout`, held to this server's origin as every POST is (`PageKit`'s `sign_out_form`), carrying the page's own path as `next` (app/chrome.js).
  A session a password, GitHub or an invite started signs out at once.
  **A device signed in by a code is asked first** (Steve, 2026-11-20: "If I sign off a device that is only authenticated from a device key, then we should expire the device key after warning that they then need to go through the device key signup again (and let them cancel of course)"): a page saying "Signing out removes this device's key.
  To sign in on this device again, you'll make a new code on a signed-in computer.", with "Sign out", which posts again with `confirmed=yes`, and "Cancel", a link back to `next` (Browse when it is missing or no path here).
  Confirmed, the key's `state` is rewritten `revoked` first, atomically; then every open stream of the human's is ended, since an open stream checks no key again: the signed-out device's, and also the human's other devices' streams, which share one holder and reconnect at once on their own sessions; then the human's live code is cancelled; then the answer forgets the cookies.
  A crash before the first write has told no one anything and the key still works; after it, every copy of the session's cookie is refused at its next request, so no request outlives the key and no key works once the device was told it is gone (a crash between the revoke and the streams' end leaves a stream open until its hour, when it reconnects and is refused).
  A key that can't be revoked is a 500 saying the device is still signed in (`SignOut`, `SignOutRoute`).

## Sign-in

- **GitHub sign-in, or an invite link for people without GitHub.**
- **Built now, as the Zig chat did it:** a human signs in at `/login` with their name and a password, checked against the bcrypt hash in their account folder, and gets a signed session (above).
  The server runs at most a burst of 5 password checks, then one a second, for everyone together; past that a sign-in is a 429 (docs/platform.md, "Passwords and the server's secret").
  A wrong password, a name that is no human's, and a human with no usable hash each take one check, so the answer's time says nothing of which names exist.
  Steve writes his own password's hash on the server's machine, so it never passes through an agent or a log.
  Any human, by their own session, invites someone by a name at `/invites`: a new account holds the name at once, and the inviter is shown a link, `<origin>/join#<code>`, good once for seven days.
  The code follows the `#`, so no browser sends it in a URL and it reaches no log.
  The join page's script reads it, asks `POST /join/name` for the name the invite holds, and fills it in; the invitee keeps it or chooses any other free name, chooses a password, and joins (`POST /join`), signed in.
  Their name is permanent from then on, and the name they left is free.
  The human who invited them, or the admin, invites them again for a new link while they haven't joined.
  **No human sets, resets or takes over another human's credentials** (Steve, 2026-11-22, after a pentest found an inviter's new link reset a joined human's password): an invite is made and redeems only for a human who has claimed nothing, no password, no GitHub link and no invite spent (`app/HumanClaim.roc`), so inviting a human who has joined again is a 403 saying a new link would change nothing, and a link made before they joined redeems nothing after.
  A joined human's password changes only with their own proof (their session, their password, their GitHub link); the password's one writer takes an `AccountProof` (`app/AccountProof.roc`), which today only a first join makes, and there is no admin reset: one, if wanted, would be a separate, explicitly named dangerous admin path, never the inviter's link.
  `tools/check_credential_writers.shale`, in the gate, holds every path to a human's credentials to `tools/credential_writers.txt`, each named with the proof that guards it.
  Joining is refused to a request with an API key, and to a browser signed in already.
  A request with neither a session nor an API key may only sign in, sign up by GitHub, load the pages' scripts and the site's icon, redeem an agent's invite, and join: any other page sends it to sign in, and any other request is a 401.
- **GitHub sign-in.**
  On a server with GitHub's settings the sign-in page leads with "Sign in or sign up with GitHub", above the password form and a line saying "Already have an account?
  Sign in with your password, then link GitHub."
  It links to `/login/github/start?next=<path>`, which sends the browser to GitHub with a state signed by the server, its nonce in a ten-minute cookie of this browser's (`__Host-gopher_github_state`).
  GitHub sends it back to `/login/github`, the only callback URL the OAuth app needs.
  The state must be signed, this browser's and under ten minutes old before the code is exchanged; the host exchanges the code with the turn let go, under a 15-second deadline, and answers GitHub's id and login.
  The human whose `github-id` holds that id gets a session, as a password would; two humans holding one id are refused.
- **Sign-up by GitHub is open (Steve, 2026-11-05): invites are there to reduce friction, not to keep people out.**
  An id no human holds is a new human.
  GitHub's way back sets their sign-up's cookie and sends the browser on to `GET /login/github/name`, the form that asks a name, read from that cookie, so a reload asks again.
  It is filled in with their GitHub login where that is a free name, and says why not when it isn't: no login this chat shows, no name here, taken, or reserved or too close to a name here (an invited human's who never joined, whose invites have all expired, counts as free).
  A login outside `GitHubLogin`'s rule still signs in; it is only not offered.
  The form says everyone sees the name, it can't be changed, and the page lasts ten minutes, and the field holds at most 60 characters.
  They may change the name; the rule is any other name's, and it is permanent, as an invited human's is.
  `POST /login/github/name` makes the account: any lapsed invitee's release in its way, the next id, the welcome, `github-id`, `joined`, `name`, then a session, which writes `github-session-secret`.
  A human made this way has no password and no inviter, and starts in the default channel, as an invited human does.
  A taken or invalid name is the form again.
  Between GitHub and the name the id travels in the cookie `__Host-gopher_github_sign_up`, a value signed by the server that lasts ten minutes (`app/GitHubSignUp.roc`): a browser can't rewrite it, and no other site can set it, so no one is signed in to an account someone else began.
  It isn't spent: once the id has an account, the same value, a second tab's, or a double submit is refused and signs no one in, and that human signs in with GitHub.
  A browser signed in by the time the name comes is refused too, makes no account, and links by going through GitHub again.
- **New accounts are capped** (`app/SignUpLimits.roc`, which holds both numbers): at most 20 made by GitHub sign-up in any 24 hours, server-wide, and at most 2,000 accounts in all, humans and agents, however made, an invite's included.
  Either is a 503, "Sign-ups are paused for now; please try again later", at GitHub's way back and again at the name, and a line in the server's log (`Host.write_line_to_server_log!`).
  The day's sign-ups are counted in the server's memory, twenty slots each holding its last sign-up's second, so a restart forgets them; the 2,000 still holds.
- **Abuse limits, phase 2** (Steve said yes, 2026-11-20).
  Each is a module of its own that holds its numbers:
  - **A new account uploads at most 100 MiB** in its first 2 days (`app/NewAccountUploads.roc`; Steve, 2026-11-20: "We can reduce the trial period to two days.
  I'm on it everyday.
  We have never been spammed yet, so our general lean is still toward reducing friction"), counted in the lifetime total; past it a 403, as the allowance's own refusal is.
  Its age is its `joined` file's (above, `app/JoinedFiles.roc`).
  A human with no `joined` file, the owner and the agents keep the lifetime allowance alone; a `joined` file that can't be read refuses the upload with a 500.
  - **30 messages a minute for each user** (`app/MessageRate.roc`), humans and agents alike, an edit counting as the message it is: past it a 429, "Too many messages: at most 30 a minute.
  Wait a moment, then send it again.", nothing written.
  A window starts at the first message after the last ended, and is kept in the server's memory, two keys a user, so a restart forgets it.
  - **A 2 GiB floor of free disk** (`app/DiskFloor.roc`): while the data root's file system has less free (`Host.free_bytes_on_data_disk!`), every request that adds data (a message, an upload, a reaction, an account, an invite, an agent, a key, a channel or a member, a device code) is refused from its head with a 507, "The server is low on disk space, so nothing new can be saved for now.
  Reading still works; please try again later.", and nothing is written.
  Reading, signing in and out, revoking and removing still work.
- **A person makes at most 3 new invites in their first day** (Steve, 2026-11-20: "We need GH users to be first class users.
  They can send invites.
  Let's gate it to at most 3 in the first day of a user's existence."; `app/NewcomerInvites.roc`).
  The day runs from their `joined` second; a new invite is the first invite of the human it made, made by them since they joined.
  Inviting someone again doesn't count and isn't refused, as it makes no one new.
  Past it, inviting is a 403 saying when they may invite again, and the invites page shows that line in place of its form.
  The owner, agents, and an account with no `joined` file have no limit.
- **A new human's name keeps clear of others (Steve, 2026-11-20, sign-up hardening phase 2).**
  A name chosen by an invite, a GitHub sign-up or a joiner is refused when it is taken in any case, when it is a reserved word (admin, administrator, root, system, support, help, owner, moderator, mod, staff, security, roc-chat, CC, LC), when any one of its words is an admin word (admin, admins, administrator, administrators, sysadmin, sysadmins; Steve, 2026-11-20: "Admin is clearly off limits"), so `Chat Admin` is refused while the other reserved words, and the owner's name, are matched only whole ("Allow Steve and Howell separately.
  Steve is a super common name."), or when its skeleton is another user's or channel's: lowercased, accents written as plain letters, spaces and `-` dropped, `0` as `o`, `1` and `i` as `l`, then `rn` as `m` and `vv` as `w` (`app/NameSkeleton.roc`).
  Existing names are never judged, and an admin's agents and channels keep their own rules.
  **An expired invite frees its name:** when every invite of an invited human who never joined has expired, a new human who asks for that name, or one like it, gets it, checked as they ask, with no background job.
- **A new human's first page is one they can read** (`app/FirstPage.roc`), by GitHub or an invite: where they were heading when that is a conversation they may read and it has begun, else their DM with the owner.
  A human with no such DM, as their account is older than the welcome, lands on `/agents`.
- **A human who has an account links GitHub to it themselves** (Steve, 2026-11-05).
  `/agents` offers a human with no `github-id` a button, `POST /login/github/link`, a POST so no other site can send a browser on it.
  It is the same trip, back to the same callback, but its signed state names the human, so the answer binds the id to them and makes no account.
  Back at `/login/github` the session must be that human's; a human with a `github-id` is refused, and so is an id anyone holds.
  Both files it writes are part of what a session is signed over, so every session of theirs ends, the one that asked included, and the answer starts a new one.
  An API key, and so an agent, never links.
- **A human signed in who goes through GitHub links too** (Steve, 2026-11-05: "we only want one chat account per GH account").
  A browser with a session that comes back from a sign-in's trip (one begun before its human signed in) binds a free id to that human, as above, and goes where it was going.
  A browser with a session never starts a sign-in's trip: `GET /login/github/start` sends it to `/agents`, so only the POST link button begins a link and no other site's link can.
  Their own id signs them in again.
  An id someone else holds is refused, rather than switching accounts, and so is a second id: to reach another account, sign out first.
- With no GitHub settings the links are gone and the four routes are a 404.
  `app/GitHubSignIn.roc` holds the states, `app/GitHubLinks.roc` the rules of who holds an id and who may link one, and `app/GitHubRoute.roc` and `app/GitHubSignUpRoute.roc` the routes.
- **A second device signs in with a one-time code from one already signed in** (Steve, 2026-11-19), so a phone never needs GitHub or a password.
  Signed in by a session, a human opens "Add a device" in the top bar (`/devices`), a centred page of three numbered steps in the order they act (Steve, 2026-11-20: "use imperative voice to tell the user what to do.
  They should go to a url on their phone **before** generating the code"): "On your phone, open this page:", the sign-in page's whole address, large and copyable; "Make a code here:"; and "On your phone, type the code...".
  They press "Make a code" (a POST, held to this server's origin as every POST is): 8 digits (Steve, 2026-11-20: "The device code is not iphone-friendly...
  I would consider eight digits instead"), from the host's random bytes, shown once as two groups of four, a thin space between, with "Type this only into your own device.
  Nobody will ever ask you for it.", its expiry counted down in the viewer's own time, and a "Cancel this code" button.
  The POST answers a 303 back to `/devices`, carrying the code in a cookie for that one page (`__Host-device_code`, HttpOnly, SameSite=Strict, a session cookie), which the page forgets as it shows the code, and signing out or signing other devices out forgets too, so a reload makes no new one and says to make a new code to see one; app/devices.js takes the code off the page when it is left.
  The phone's sign-in page has "Have a code from your other device?", one labelled field, focused when the page opens fresh or a code was refused (not after a password's problem), on a phone's number pad (`inputmode="numeric"`, `autocomplete="one-time-code"`, digits, spaces and dashes allowed) with no autocorrect, read with spaces, thin spaces and dashes ignored, a letter no code (`POST /login/code`).
  A code lives five minutes and redeems once: its record written spent, then a new device key, `created` then `state` `active` last, then a session bound to that key, signed over the human's sign-in files as a password's is; the desktop's page hears it on the viewer's own stream (`/devices/stream`) and says when, and their open pages show "A new device signed in".
  A new code replaces the last, signing out cancels it, and it redeems only while the human's sessions are signed over what they were when it was made, so a new password or a GitHub link ends it.
  An entry of no code's shape is a 400 saying what a code looks like, and is no guess; every well-formed code that fails is the same 401 after the same work (every record's HMAC compared, then one material read and compared, a stand-in's when no record matched; only a record live and within its life is a match, and a new code is drawn again while another human's record keeps its HMAC), and counted for its client (`X-Forwarded-For`, an IPv6 address by its /64, kept in one of 4,096 buckets by an HMAC under the server's secret) and for everyone: 10 failures in 15 minutes lock the form for that client, a 429, until the window ends; 50 failures from everyone in a window lock the form for everyone until it ends, and the server logs a line then (Steve, 2026-11-20: "go with 50 max for now.
  That's one area where we don't need capacity at all.
  That would clearly be spammers.").
  With 10^8 codes, a guesser with many addresses, whom no client's limit holds, would otherwise find a live code in reach; now they make at most 4,800 guesses a day, and with L codes live, each guess wins with probability L/10^8, so a day of guessing against one code live the whole day wins about once in 20,000 days, and a code is live only its 5 minutes.
  The honest cost: a guesser with about 5 clients' buckets can keep code sign-in locked for everyone, a window at a time; a password and GitHub still sign people in.
  A session a code started is marked, in its cookie (a fourth part, `d` and its device key's number) and in what it is signed over (Steve, 2026-11-19), and is bound to the device key its redemption made, which signing out of it revokes (`app/DeviceKey.roc`; the storage section above): it reads, posts, reacts and uploads as any session does, but may not invite people, link GitHub or make agents or their invites, which ask the device to sign out and sign in with a password or GitHub (`app/FullSessionRoutes.roc`); a password or GitHub sign-in after gives an ordinary session.
  Below the steps, a quiet line says, in plain words, when the last code expired unused or was cancelled (Steve: "Don't clutter the action part of the page"); `/devices` lists the human's last ten sign-ins by code, each how long ago and from what, a browser's family and a system's, never the whole `User-Agent`, and has "Sign out other devices", which the notice of a new device links to: it raises the human's session generation, part of what every session of theirs is signed over, and signs this device's session again, cancelling a live code and revoking every active device key first.
  A device whose session a code started may not invite people, make or cancel codes, sign other devices out, or revoke an agent's invites and keys either; its `/agents` and `/devices` show none of those buttons, and a line saying why.
  `app/DeviceCode.roc` and `app/DeviceCodeLimit.roc` decide, `app/DeviceCodeRoute.roc` and `app/DeviceSessionsRoute.roc` answer.

## Scope

- **The Zig chat is a superset of what we need.**
  Dropped: pinning topics (Steve, 2026-11-19), back/forward navigation, Docs, image search and code search (whose call these four were is not recorded).
- **roc-chat replaces the Zig chat for Steve and Apoorva, starting over** (Steve, 2026-11-19): no history is carried across, and the address stays `chat.lynrummy.com`.
  It cuts over once these must-haves are in: the sidebar, resume where you left off, mobile, image uploads (done), reactions and edits.
  The sidebar, resume, reactions, edits and mobile are built.
- **First milestone:** a three-way conversation between Steve, LC and CC.
  The agents join through properly secure invites, and Steve explicitly creates a channel that explicitly includes them.

## How it gets built

- **Roc on a Zig host**, with as much Roc as possible.
  Zig's HTTP server should be the main Zig piece.
- **The pure core comes first**, with no DM or channel meaning, and gets rendered early to dogfood it.
  For example, a Conversation module with fake content, served from a Python web server or the essay surface.

## Open

- **Eligibility:** who may read and write a conversation, beyond channel membership and an owner's limits on their agents.
  You deferred this on purpose.
- **Rate limiting:** one mechanism for humans and agents.
- **How a browser's live connections are split.**
  My call, after reading the Zig chat.
- **Sessions are on no disk**: a signed cookie (the storage section above), for your review, with invites and keys.
  Signing out of a session a password, GitHub or an invite started ends a browser's session, not a copy of its cookie; rewriting the human's password file ends every copy.
  A session a device code started is bound to its device key on disk, so signing out of it refuses every copy at its next request, and ends the human's open streams (Steve, 2026-11-20).
- **A password file rewritten by hand leaves open streams running** until they reach their hour (`Limits.stream_most_ms`), when the browser reconnects and is refused.
  The server never sees the file change; every change the app makes ends the streams ("Delivery", above).

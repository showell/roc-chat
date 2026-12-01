# The platform: what the Zig host gives the Roc

The host is small on purpose. It serves HTTP with no routing, and it offers a few general file primitives, a clock, random bytes, and the crypto that needs a secret or a slow hash. The Roc decides everything else: routes, file layout, formats and pages. The primitives know nothing about chats.

- Roc's declarations: `platform/Host.roc` (the primitives) and `platform/Http.roc` (the request and the response).
- Zig: `host/file_primitives.zig` (the primitives and their tests), `host/remembered_seconds.zig` (the seconds kept in memory), `host/search_index.zig` and `host/search_tokens.zig` (the search index), `host/sign_in_primitives.zig` (bcrypt, the HMAC and the server's secret), `host/github_client.zig` (GitHub's settings and its code exchange; `host/fake_github.zig` stands in for GitHub in tests), `host/http.zig` (the server), `host/main.zig` (its command line, and `hash-password`), `host/bus.zig` (where a stream's frames are published), `host/sse.zig` (a stream's headers, keepalive and cap), `host/seam.zig` (the C seam: the table that gathers its parts, `host/seam_*.zig`). `host/seam_test.zig` holds every record and tag to `roc glue`'s layout.
- The only caller of the file primitives is `app/FileFacts.roc`, and the feature modules above it (`app/*Files.roc`) alone know which file holds what.

## Where a new primitive goes

A primitive is declared in `platform/Host.roc` and answered in Zig by a `pub export fn` of the same name, in the seam's part for its concern. `host/seam.zig` is only the table: its `entries` and `primitive_parts` name every part.

| Part | What it answers |
|---|---|
| `host/seam_call.zig` | Not a primitive's home: the call, its arena, the Roc lists and the runtime every part stands on. |
| `host/seam_entries.zig` | The app's five entries and the records of `platform/Http.roc`. |
| `host/seam_files.zig` | Files under the data root, and the data disk's free bytes (`host/file_primitives.zig`); the folders watched for changes (`host/folder_watch.zig`). |
| `host/seam_system.zig` | The clock, random bytes, SHA-256, CRC-32 and the server's log. |
| `host/seam_streams.zig` | A frame published on a key, a holder's streams ended (`host/bus.zig`, `host/sse.zig`). |
| `host/seam_remembered_seconds.zig` | The seconds kept under a key (`host/remembered_seconds.zig`). |
| `host/seam_kept_bytes.zig` | The bytes kept under a key (`host/kept_bytes.zig`). |
| `host/seam_search.zig` | The search index (`host/search_index.zig`). |
| `host/seam_sign_in.zig` | bcrypt and the HMAC with the server's secret (`host/sign_in_primitives.zig`). |
| `host/seam_github.zig` | GitHub's settings and its word on a code (`host/github_client.zig`). |

A primitive's answer records live beside it, in its part. A new concern gets a new part, named in `primitive_parts`. Then `shale tools/glue.shale` regenerates the glue, and `zig build test` holds every part's functions to it: `host/seam_test.zig` gathers the names from the listed parts alone, so a part left out of the list fails it (roc glue declares functions no listed part has), and so does a name two parts declare. Its held count of primitives changes with the new one.

## The data root and confinement

Every path is relative to one data root, the folder the server is started with (`roc-chat <data folder>`). The host's **path rule** (`path_rule` in `host/file_primitives.zig`) refuses a path that:

- is empty or longer than 1,024 bytes;
- is not UTF-8;
- is absolute;
- has an empty part (`a//b`, a trailing `/`);
- has a part starting with `.`. This covers `.` and `..`, hidden files, and the temporary file a replace writes;
- holds a NUL.

**A link is never followed, at any part of a path.** Each folder is opened from the one before it with `O_NOFOLLOW`, and so is the file. The kernel therefore refuses a link in the same call that opens what is used, so nothing is checked first and swapped later. A refused path answers `PathRefused`, and nothing is touched.

## Failures

The same tags mean the same thing everywhere:

| Tag | Meaning |
|---|---|
| `Missing` | Nothing is there: the file, or a folder on its path. |
| `MissingDirectory` | A write's folder does not exist. Writes never make folders; `make_directory_and_its_parents!` does. |
| `NotUtf8` | The bytes to write, or the bytes read, are not UTF-8. Nothing is written, and nothing is handed back. The binary primitives never answer it. |
| `PathRefused` | The path breaks the rule above, or passes through a link. |
| `Failed` | Anything else: a disk error, a folder the server may not enter, a failed fsync, a file over 17 MiB. The host logs the primitive, the path and the error. |

`Missing` and `Failed` are never one answer. A file that exists but can't be read must never look absent, or it would be written over.

## The file primitives

Each takes its path as bytes. Each write is durable before it answers: the file is fsynced, and so is every folder whose entries changed.

**`read_utf8_bytes_from_file! : List(U8) => { bytes : List(U8), status : [Failed, Found, Missing, NotUtf8, PathRefused] }`**
The whole file, if it is UTF-8 and at most 17 MiB (`read_most`). `bytes` is empty except when the status is `Found`. *Why:* the chat reads a conversation whole.

**The cap is a safety net, not the rule.** The app limits a transcript to 16 MiB (`Transcript.most_bytes` in `app/Transcript.roc`, its one home): a message whose record would grow the file past that is refused with a 409, before anything is appended. The host's cap sits strictly above it, so every file the app wrote stays readable, and only a file the app did not write can reach it. Without the app's limit, a conversation appended past the cap would answer 500 to every GET and POST for good.

**`append_utf8_bytes_to_file! : List(U8), List(U8) => [Appended, Failed, MissingDirectory, NotUtf8, PathRefused]`**
Opens the file with `O_APPEND` and makes it when it is missing (then also fsyncs the folder). It writes the bytes and fsyncs the file. A failed fsync answers `Failed`, but the bytes may already be in the file: the answer means they may not last, not that they are absent. *Why:* a message is one record appended to its transcript.

**`create_file_with_utf8_bytes_unless_it_exists! : List(U8), List(U8) => [AlreadyExists, Created, Failed, MissingDirectory, NotUtf8, PathRefused]`**
An exclusive create (`O_EXCL`), fsynced. If anything is already at the name, the answer is `AlreadyExists` and nothing changes. *Why:* one-time records such as a user's file or an invite, where two writers must never both win.

**`replace_file_with_utf8_bytes_atomically! : List(U8), List(U8) => [Failed, MissingDirectory, NotUtf8, PathRefused, Replaced]`**
Writes a temporary beside the file (`.<name>.replacing`), fsyncs it, renames it over the file, and fsyncs the folder. A failure before the rename leaves the old file whole. The next replace takes over a temporary left by a stopped one. *Why:* rewriting a small file, such as reactions or preferences, without ever leaving a half-written one.

**`read_binary_bytes_from_file! : List(U8) => { bytes : List(U8), status : [Failed, Found, Missing, PathRefused] }`**
The whole file as it is, with no UTF-8 check, at most 17 MiB (`read_most`, as a text read). *Why:* an uploaded image is served from its file.

**`create_file_with_binary_bytes_unless_it_exists! : List(U8), List(U8) => [AlreadyExists, Created, Failed, MissingDirectory, PathRefused]`**
The exclusive create above, for bytes of any kind. *Why:* an uploaded image is kept under a fresh name, and a name is never written twice.

**`make_directory_and_its_parents! : List(U8) => [Failed, Made, PathRefused]`**
Makes each missing folder on the path and fsyncs its parent. Folders that already exist count as `Made`. A file in the way is `Failed`. *Why:* the writes above never make folders, so making them is a separate, visible step.

**`list_names_in_directory! : List(U8) => { names : List(List(U8)), status : [Failed, Found, Missing, NotUtf8, PathRefused] }`**
The folder's names, sorted bytewise, never one starting with `.`. A name that is not UTF-8 makes the answer `NotUtf8`. *Why:* to find a place's topics, and later the users.

**`watch_folder_for_changes! : List(U8), [Alone, WithItsFolders] => [Failed, Missing, PathRefused, Watched]`**
The folder watched for changes from now on, and with `WithItsFolders` each folder directly in it, through the kernel's inotify (`host/folder_watch.zig`); a folder already watched stays so. Each folder above it, the data root included, is watched too, for a name made, renamed or removed in it and for itself moved or removed: a watch follows its folder, not its path, so a folder moved away and another put in its place is told of there. The folder is opened as a listing opens it, no link followed, and the watch is set on what was opened, through `/proc/self/fd`. `Missing` when it is not there, those above it watched, so its making is a change; `Failed`, logged, when the kernel refuses a watch (too many, or no memory), and then some of the folders may not be watched. *Why:* the directory is kept in memory between requests (`app/DirectoryCache.roc`), and must be read again when anything in its folders changes.

**`count_changes_in_watched_folders! : {} => U64`**
How many changes the watched folders have had since the server started, a count that only grows: a file or folder made, written, renamed, removed or given new rights directly in one, by the server or by anyone else, and a watched folder moved or removed; a read is none, and a change the kernel's queue dropped counts as one. A fact: what to do with it is the app's. *Why:* the app takes the count before it reads a folder's files, and reads them again once it has moved, so an edit made by hand is seen by the next request as the app's own writes are.

## The clock and randomness

**`current_utc_seconds_since_epoch! : {} => I64`**
Whole seconds since 1970-01-01T00:00:00Z, from the real-time clock. `Timestamp.at_second` makes this a moment, and `DateTime.from_timestamp` turns that into a message's time. *Why:* the server, not the client, dates every message.

**`fill_with_random_bytes! : U64 => List(U8)`**
That many bytes from the OS's secure source, at most 1,024. Asking for more, or the source failing, stops the server: the first is a bug in the app, and in the second case nothing safe can be handed back. *Why:* an agent's key and an invite's code are 32 of them, and an uploaded image's name 16.

**`sha256_of_bytes! : List(U8) => List(U8)`**
The SHA-256 digest of the bytes, 32 bytes, from Zig's standard library. *Why:* the chat keeps a key's or an invite's secret only as its hash (`app/SecretHash.roc`), and the Roc holds no crypto of its own.
**`crc32_of_bytes! : List(U8) => U32`**
The CRC-32 of the bytes, gzip's (`std.hash.Crc32`, the reflected polynomial 0xEDB88320). *Why:* a conversation's download is a `.tar.gz` the Roc builds (`app/Tar.roc`, `app/Gzip.roc`), whose trailer holds its tar's CRC-32. The Roc runs at `--opt=dev`, where a loop over each byte costs about 0.2 s a MiB, in the turn; the host's costs milliseconds.

**`free_bytes_on_data_disk! : {} => U64`**
The bytes the data root's file system has free for the server, as `df` counts them: `fstatfs(2)` on the root's descriptor, `f_bavail` blocks of `f_frsize` bytes (`f_bsize` where the kernel gives no fragment size), in `DataRoot.free_bytes_on_data_disk` (`host/file_primitives.zig`). A fact, not a verdict: the floor is the app's. A failed `fstatfs` is logged and answered as 0, so a disk the host can't ask is never taken for a roomy one. A test sets the root's `free_bytes_for_test` and is answered that instead, so the end to end reaches the floor without filling a disk; the server's own root never sets it. *Why:* every request that adds data is refused while under 2 GiB are free (`app/DiskFloor.roc`).

## Passwords and the server's secret

The server's secret is the file `.session-secret` in the data root: 32 random bytes as 64 lowercase hex digits, readable by its owner alone, made once when the server starts on a folder that has none (`ServerSecret` in `host/sign_in_primitives.zig`), and read then; one shorter than 32 bytes or longer than 256 stops the start, and so does one whose mode gives its group or anyone else any right (`mode & 0o077`), with a message saying to `chmod 600` it. Its name starts with `.`, so the path rule keeps every file primitive from it: the Roc signs and checks bytes with it, and can never read it. Removing it and starting again makes a new one, and every signature made with the old one stops matching.

**`hmac_sha256_with_server_secret! : List(U8) => List(U8)`**
The HMAC-SHA256 of the bytes under the server's secret, 32 bytes. *Why:* the app signs a session (`app/Session.roc`) and never holds the key.

**`hmac_sha256_with_server_secret_matches! : List(U8), List(U8) => [DoesNotMatch, Matches]`**
Whether the second is the HMAC-SHA256 of the first under the server's secret, compared in constant time; a second of any length but 32 does not match. *Why:* a session's check, which no timing tells anything of.

**`bcrypt_hash_of_password! : List(U8) => List(U8)`**
A fresh bcrypt hash of the password, at cost 10, under 16 random bytes of salt, in its modular-crypt form (`$2b$10$` and 53 more bytes). A password longer than 72 bytes is hashed by HMAC-SHA512 first, as Zig's bcrypt does. *Why:* the same hash `roc-chat hash-password` writes, for an invited human's password, which they choose as they redeem their invite (`app/HumanInvitesRoute.roc`). It runs in the turn and is not spent from the bucket below: only a live invite's code reaches it, and each code is spent by its one redemption. The session the redemption starts is signed over the hash it wrote, so a redemption ends every session of its human signed before it.

**`password_matches_bcrypt_hash! : List(U8), List(U8) => [DoesNotMatch, Matches, NotABcryptHash, TooManyChecks]`**
Whether the password, the first, is the one the bcrypt hash, the second, was made from; `$2a$`, `$2b$` and `$2y$` hashes are read alike, at a cost from 10 to 14 (`is_acceptable_bcrypt_hash`). A second that is no bcrypt hash, another scheme or a cost outside that range included, is `NotABcryptHash`, never a wrong password, so a torn file is said as one; the host logs it. A check costs about 70 ms in a release build. **Every check is spent from one bucket**, the server's for every client (`PasswordChecks` in `host/sign_in_primitives.zig`): it holds 5 checks and gains one back each second (`password_check_burst` and `password_check_refill_ms` in `Limits`). When it is empty the answer is `TooManyChecks` at once, nothing compared, and the app answers a 429. So guessing runs at one password a second at most, and a flood of sign-ins costs a few percent of one core. **bcrypt runs with the turn let go** (`host/seam_sign_in.zig`): the check is spent in the turn, then the call is set aside, the turn released, the hash compared, and the turn taken back before the Roc goes on. The Roc's answer still comes from within the turn, from what it read before the check and the verdict; another request may be answered while the check runs, so the app must not lean on what it read before it staying true. Signing in leans on nothing that may change: the session it signs is signed over the hash it checked (`app/Session.roc`), so a password rewritten meanwhile leaves a session that admits no one, and a user, once made, is never removed. *Why:* signing in (`app/SignInRoute.roc`), which also checks `dummy_hash` where a name has no hash to check (no such user, an agent, no password file, or one holding no hash), so its time tells no one which names exist.

## GitHub

The host holds GitHub's settings, read once at the start (`Settings` in `host/github_client.zig`) from files in the data root: `.github-client-id` and `.github-client-secret`, and, when GitHub is elsewhere, `.github-oauth-base` and `.github-api-base`. Each must be readable by its owner alone. No file at all means no GitHub, and the app offers none. Any file with the id or the secret missing, a file open to others, an empty or over-long one, and a base URL that is neither `https://` nor `http://` to a loopback literal each stop the start, saying which. Each name starts with `.`, so no file primitive reaches them.

**`github_sign_in_settings! : {} => { authorize_base : List(U8), client_id : List(U8), status : [Configured, NotConfigured] }`**
The public half of the settings: the browser sees both in the URL it is sent to. *Why:* the app builds that URL and decides whether to offer GitHub at all. The client secret has no primitive.

**`github_identity_for_code! : List(U8) => { github_id : U64, login : List(U8), status : [Busy, Denied, Failed, Identified] }`**
GitHub's word on a code: the host posts it to `{oauth base}/login/oauth/access_token` with the client id and secret, asks `{api base}/user` who the token belongs to, and wipes the token. `Identified`, with the id and login GitHub answered; `Denied` when GitHub said no; `Failed` when it didn't answer within its deadlines (5 s to connect, 15 s for the whole) or made no sense; `Busy`, GitHub not asked, when 4 exchanges are in flight already, server-wide (`exchanges_most` in `host/github_client.zig`, counted under the turn), which the app answers with a 429 and its log line `answered busy`. The login is a fact, unchecked: `app/GitHubLogin.roc` judges it. **The exchange runs with the turn let go** (`host/seam_github.zig`), as a password's check does, so no request waits on GitHub, and the app must not lean on what it read before the call staying true. It reads the `github-id` files after it. A new human's account is made by a later request, in one turn with no call that lets it go, so two sign-ups can't both find an id free. *Why:* signing in (`app/GitHubRoute.roc`), where the client secret and the token stay out of the Roc.

**`roc-chat hash-password`** is the way a password's hash is made on the server's machine: from a terminal it asks twice with the echo off, and puts the echo back however it ends (a refusal, Ctrl-C, a hang-up, `SIGTERM`); else it reads stdin's first line. It refuses a line over 4 KiB, two that differ, and any password the sign-in form would refuse, by asking the app (`roc_password_verdict : List(U8) -> [Accepted, Refused]`, `password_verdict` in `app/main.roc`, which reads the bytes as the form does), so the rule (`app/Password.roc`: 1 to 72 bytes of UTF-8) has one home. It prints the hash and a line end. Its owner redirects it into the user's `password` file (docs/design.md, "Storage"); the password reaches no log, no argument list and no agent.

## The start

`roc_start : {} => [Failed, Ready]`, once, after the server has bound its port and before it accepts a connection (`start_app` in `host/http.zig`). *Why bind first:* a port another process holds stops the start before the data root is read or seeded, so a second server never touches the first one's data; connections that arrive while the app starts wait in the kernel's backlog. An empty data folder gets the first chat (`app/FirstStart.roc`, `first_directory`, written by `app/DirectoryStore.roc`); one that holds a chat is read; one that holds part of one, or can't be read, is `Failed`, and `listen` closes its port and returns `error.AppStartFailed` rather than serve from it. An account folder with no `name` is one cut short as it was made, and is no account: the chat still starts. Then the host reads the server's secret, making it first if there is none.

The server is `roc-chat <data folder> [--port <n>] [--public-origin https://<name>]`. `--public-origin` names the origin a proxy on this machine serves it under: `https://`, a lowercase host name, and a port or none, nothing else (`is_public_origin` in `host/main.zig`); the host hands it to the app on every request, as it does the port.

## HTTP, with no routing

`roc_admission : Http.RequestHead => Http.Admission`, then `roc_handle_http_request : Http.Request => Http.Response`

- **A request's head is judged first**, before any body is read. The head is `{ method, path, headers, port }`, each as in the request below. The app answers `Refuse(response)`, which the host writes without reading the body, or `Admit({ body_most, body_grace_ms })`: the host reads a body of at most `body_most` bytes (past it, 413), within what is left of the request's read time and `body_grace_ms` more (past it, 408). So the app holds every limit on a body: a form's 64 KiB, and an upload's 10 MiB image with 64 KiB for its form and five minutes more (`form_body_allowance` and `upload_body_allowance` in `app/Admission.roc`; the judgement reads the directory, since an upload's room is given only to a conversation the directory holds), and a request from another origin costs nothing but its head. A GET with no `Authorization` header is admitted from its origin alone (`Admission.is_plain_read`): it adds no data, uploads nothing and carries no key to refuse, so its head reads no directory. A refusal that is a stream, or that a response's own rules refuse (below), is the app's bug: a 500. The platform lays the admission flat for the host (`admission_for_host` in `platform/main.roc`).

- **A request** is `{ method, path, query, headers, body, port, public_origin }`, all but the port as bytes. The method is `GET` and so on. The path runs up to any `?`, and the query is what follows it, undecoded. The headers are as sent, and the body is read whole. The port is the one the server listens on, and the public origin the one it was started with, or empty: facts the app needs to know its own origins (`app/RequestOrigin.roc`).
- **The response** is `{ status : U16, headers, body, kind : [Whole, Stream], stream_keys, stream_holder, write_grace_ms : U32 }`. A `Whole` answer is written as given, and names no stream (its key and holder are empty). It has the host's write time and `write_grace_ms` more to be written (below): 0 for every answer but a download's, which has a minute in all (`DownloadRoute.write_grace_ms`), since its 32 MiB on a slow link would not fit 10 s. A status that isn't a real one, or a header holding CR, LF or NUL, is a bug in the app: the host answers 500 instead.
- **A stream** (`Stream`) is held open: status 200, the host's stream headers (`text/event-stream`, `no-cache`, no proxy buffering) and then the app's, the body, and then every frame published to any of its `stream_keys` (1 to 4 keys, each of some bytes; `sse.keys_most`) while it is open, each written as it is, in the order published: a conversation's page holds one stream on its conversation's key and its viewer's own (`app/Presence.roc`), so a page never needs two. The host subscribes the stream to its key before the call that answered it ends, so a frame published by a later call reaches it, and the body (the app's backlog, read in the same call) holds everything before. A stream quiet for 25 s sends a comment line, `: ping`. A stream ends when a write fails, or when its mailbox (16 frames) overflows, so a reader that falls behind is ended rather than shown a gap; the browser reconnects and the app resumes it. A stream also ends once it has been held an hour (`Limits.stream_most_ms`), so its client reconnects and is asked again who it is. `stream_holder` names who holds it, 1 to 64 bytes: a holder keeps at most 8 streams, one more refused with a 429 and its open ones left, and at most 64 are held in all, the busiest holder's oldest ended for a new one when all are held. A stream answered with another status, no key, more than 4 keys, an empty key or holder, a holder over 64 bytes, or a `write_grace_ms` but 0 (each of its writes has the host's own time) is the app's bug, a 500.

**`publish_bytes_to_streams_on_key! : List(U8), List(U8) => {}`**
The bytes, as they are, to every stream held open on the key; none there, and nothing is sent. The host copies them, and knows nothing of what they mean: a key and the frames are the app's (`app/ConversationStream.roc`). *Why:* an open page sees a new message without reloading.

**`replace_second_kept_under_key! : List(U8), I64 => { second : I64, status : [Found, Missing] }`**
The second kept under the key in the server's memory, replaced by the one given: the one it held before, `Found`, or `Missing`, `second` 0, when it held none (`host/remembered_seconds.zig`). A key is 1 to 64 bytes, and at most 74,752 are kept; a key outside those bounds, or no memory for one, stops the server, as the app's bug. The memory is never written to disk, so a restart forgets it, and only the Roc's calls reach it, in the turn. *Why:* when each human was last active, which presence reads (`app/Presence.roc`, after Gopher Chat's in-memory presence).

**`read_second_kept_under_key! : List(U8) => { second : I64, status : [Found, Missing] }`**
The second kept under the key, `Found`, or `Missing`, `second` 0. *Why:* which humans a sidebar draws online.

**`replace_bytes_kept_under_key! : List(U8), List(U8) => [Kept, TooLarge]`**
The bytes kept in the server's memory under the key, in place of what it held (`host/kept_bytes.zig`), as a second is kept above: `Kept`, or `TooLarge`, nothing changed, when they would pass 64 MiB kept in all, since they may come from files. A key is 1 to 64 bytes and at most 16 are kept; past either, or with no memory, the server stops, as the app's bug. Never written to disk, so a restart forgets them. *Why:* the directory's files, as last read, so a request needn't read them again (`app/DirectoryCache.roc`).

**`read_bytes_kept_under_key! : List(U8) => { bytes : List(U8), status : [Found, Missing] }`**
The bytes kept under the key, `Found`, or `Missing`, `bytes` empty.

**`write_line_to_server_log! : List(U8) => {}`**
The line in the server's log as a warning, `app: <line>`, every byte that is not printable ASCII escaped, so no line forges another. *Why:* a limit the server's owner should hear of, such as sign-ups paused (`app/SignUpLimits.roc`), a device code form under a flood of guesses, or a human's damaged device code files (`app/DeviceCodeTallies.roc`, `app/DeviceCodeRoute.roc`).

**`end_every_stream_of_holder! : List(U8) => {}`**
Every stream held by the holder ended now, its socket shut and its task woken; none held, and nothing happens. *Why:* a revoked key's agent stops listening at once, and reconnects to be refused (`app/AgentsRoute.roc`).

**Limits:** a head of at most 16 KiB (past it, 431); a body as the app admits it (above). The request must arrive within 10 s, and its body within the app's grace after that, or the answer is 408. The bodies being read or held at once, across every connection, are at most 64 MiB (`body_bytes_in_flight_most`): a request is charged its stated length, or its whole allowance when chunked, from before its body is read until it is answered, and one that would pass the cap gets a 503, its body unread. A client, as the proxy names it in `X-Forwarded-For`, has at most 32 requests in flight (`requests_per_client_most`), streams among them: each counts from when its head is read until its task ends, and one past the cap gets a 429 before the app is asked. A request with no such header did not come through the proxy, and isn't counted. The answer must be written within 10 s and its `write_grace_ms` more, or the connection is cut (`write_deadline_ms`): the socket is shut, the answer's task ends and its memory is freed, so a reader that stalls holds nothing past its deadline. After a refusal (the app's, or a 408, 413, 429, 431 or 503), the server reads and drops what the client still sends for at most 1 s before closing, so the client gets its refusal rather than a reset (`Limits` and `linger` in `host/http.zig`). Each answer the host makes itself, those refusals and its own 500s, says `x-content-type-options: nosniff`, as the app's answers do.

**Each connection is served on a task of its own, one request per connection**, and each answer says `connection: close`. One mutex, the turn, is held while a Roc call runs (the admission, then the answer), and only then: the Roc never sees two calls at once, so two writes never race. The turn never waits on the network. A body is read between the two calls, and the answer is written after the second, so a slow client holds only its own task, never the server.

**The denial-of-service bound.** A client's requests in flight are capped (above), so one client can't hold many connections. Nothing limits the connections of many clients together, or the rate at which one opens them: each connection takes a task. Sign-ins are bounded by the server's own bucket (above), and a check never holds the turn. A rate of `POST /login`s per client is nice to have: without one, a flood from anywhere empties the one bucket, and a human signing in meanwhile gets a 429 until it stops (a session already signed in is unaffected). Stock Caddy has no rate limit, so prod has none: docs/deploy.md, "The per-client cap", says what is left open.

**The server listens on 127.0.0.1 only**, and the bind address is not an option: a public name reaches it through a proxy on the same machine. The app finds who is acting from the request alone (`load_actor!` in `app/Actor.roc`). A request with `Authorization: Bearer <key>` acts as the agent its key admits, or is a 401; it is judged by that header alone, never by a cookie. Any other acts as the human its session cookie admits (`app/Session.roc`), or as no one (`Anonymous`), who may only sign in, sign up by GitHub, load the scripts and redeem an invite, an agent's or a human's. The port defaults to 9611 (`--port` changes it). **The port is the server's alone:** one another process listens on stops the start, naming the port, before the data root is touched (`listen_alone` in `host/http.zig`). The socket sets SO_REUSEADDR, so a restart binds at once past the last run's connections in TIME_WAIT, and never SO_REUSEPORT, which std's `.reuse_address` sets too and with which a second server shares the port, the kernel splitting the connections between the two.

**127.0.0.1 alone does not keep out a web page.** A browser on this machine, or on a laptop through `ssh -L`, or anywhere through the public name, carries any page's requests to the server: a form on another site can POST to it, and a name rebound to 127.0.0.1 can read a page. So the app holds every request to its own origins from its head, before its body is read (`app/RequestOrigin.roc`): the `Host` must be exactly `127.0.0.1:<port>`, `localhost:<port>` or the public origin's name; a request whose `Origin` is not the one its `Host` names (`http://` and a local name for a local `Host`, the public origin exactly for its own) is refused, so the check never relies on a proxy taking an `Origin` off; a request that writes is refused when its `Sec-Fetch-Site` is not `same-origin`; and a GET another site's page made (`Sec-Fetch-Site` `cross-site` or `same-site`) is refused unless it is a navigation (`Sec-Fetch-Mode` `navigate`), so no other page can hold a stream open as a signed-in human. A header sent twice is refused as a foreign one. Each refusal is a 403. Every answer says `Cross-Origin-Resource-Policy: same-origin`, so a browser hands none of them to another site's page. The host decides none of this; it hands the app the headers, the port and the public origin.

**An upload's room is a member's.** The head's judgement finds who is acting as the whole request's does; only someone signed in who may post in the conversation gets an upload's 10 MiB and five minutes, and anyone else a form's 64 KiB (`body_allowance` in `app/Admission.roc`).

## The search index

The one piece of the chat's logic the host holds: search's index, a port of Gopher Chat's (angry-gopher's `zig-server/src/search_index.zig` and `search_tokens.zig`), made general. It holds texts under keys, each text with a label, and counts each text's words as `app/SearchWords.roc` reads them (`host/search_tokens.zig`, its port). It knows nothing of chats or of who may read what: the app keys each topic by its conversation's page, labels each message with its author and time, decides which keys a viewer may search, and shapes the answer (`app/SearchIndex.roc`, `app/SearchRoute.roc`). **It is a cache, never the database**: nothing is written to disk, and a restart forgets it. The app fills a key from its transcript the first time a search reaches it, and adds each message to a held key after the transcript's append (`TranscriptFiles.append_message!`). **Its bounds:** at most 64 MiB of labels and texts in all (`text_most_total`), a text past it making its key unsearchable, and a key of 1 to 1,024 bytes; a key out of bounds, or no memory, stops the server. Only the Roc's calls reach it, in the turn, so it takes no lock. *Why in the host:* a search read and decoded every topic's transcript in the Roc at `--opt=dev`, 0.75 s for word suggestions over 250 topics. How the host's word rules are held to the Roc's is `docs/design.md`'s, "Search".

**`open_search_index_key! : List(U8), [Searchable, Unsearchable] => {}`**
The key held with no texts, or as unsearchable (a transcript the app could not decode), in place of what it held.

**`append_text_to_search_index_key! : List(U8), List(U8), List(U8) => {}`**
The text (the third) and its label (the second) at the end of the key's texts, so a text's place is its message's id less one. Nothing when the key isn't held, as a search reads it from its file, or is unsearchable.

**`search_index_keys_not_held! : List(List(U8)) => List(U64)`**
The places, from 0, of the keys the index doesn't hold, which the app then fills.

**`find_words_in_search_index! : List(List(U8)), List(U8), U64 => { unsearchable : U64, words : List({ count : U64, word : List(U8) }) }`**
At most `most` (the third) words of those keys' texts that begin with the prefix, folded, each with how many texts hold it: the most held first, then in byte order, none longer than 256 bytes; and how many of the keys are unsearchable.

**`find_texts_in_search_index! : List(List(U8)), List(U8), U64 => { hits : List({ key_at, label, text, text_at }), matched : U64, unsearchable : U64 }`**
The texts of those keys that hold the word as a word of their own, in the keys' order and each key's: at most `most` listed, each with its key's place, its own place, its label and its text; how many hold it in all; and how many keys are unsearchable.

## Memory and crashes

**Memory:** each connection's Roc calls share one arena, freed whole when the request ends. `roc_dealloc` frees nothing. A stream frees its arena once its first bytes are written, so a stream held for hours holds none of the transcript its call read, decoded and rendered: the hub keeps its own copy of the key, and the stream's slot its own copy of the holder. A stream ended for a newer one, when every slot is held, has its subscriber ended too, so its task stops waiting at once; a stream refused at its holder's cap holds no subscriber or slot.

**A Roc crash stops the server** and prints Roc's message. A crash means the app broke a promise, and the server does not keep answering after that.

## These are the tests of a device's sessions: a session started by a device
## code, marked in its cookie and in what it is signed over and limited to
## what such a session may do (`Session`, `SignedIn`, `FullSessionRoutes`);
## the session generation that signs every other device out
## (`Session.Material`); and the list of sign-ins by code, each device named
## coarsely (`DeviceSignIns`, `DeviceCodePage`).
import AgentsPage
import DeviceCodePage
import DeviceKey
import DeviceSignIns
import FirstStart
import FullSessionRoutes
import PasswordHash
import Route
import Session
import SignedIn
import Timestamp
import UserId
import Users

DeviceSessionsSpec :: [].{}

## Steve, the first start's founder.
steve : Users.Human
steve = FirstStart.first_directory.chat_owner()

## When a test's session is signed.
signed_at : Timestamp
signed_at = Timestamp.at_second(1_700_000_000)

## The material of a human whose password file keeps `text`.
material_of : Str -> Session.Material
material_of = |text|
	Session.Material.from_password({
		password_hash: PasswordHash.from_file(text.to_utf8()),
		github: NoGitHub,
	})

## Device key 1, which a code's redemption made.
key_one : DeviceKey.Id
key_one = DeviceKey.Id.from_str("1") ?? crash "DeviceSessionsSpec: a key's number"

## How a session bound to device key 1 was started.
code_origin : Session.Origin
code_origin = ByDeviceCode(key_one)

## Steve signed in by a session started as `origin` says, as a request's
## session admits him once its signature matched.
steve_by : Session.Origin -> SignedIn
steve_by = |origin| {
	value = Session.cookie_value({
		id: UserId.chat_owner,
		signed_at,
		origin,
		mac: List.repeat(7, 32),
	})
	claim = Session.claim_from_cookie_header("${Session.cookie_name}=${value}".to_utf8())
		?? crash "DeviceSessionsSpec: a claim"
	admitted = Session.admit({
		claim,
		verdict: Matches,
		now: signed_at,
		users: FirstStart.first_directory.users(),
	})
		?? crash "DeviceSessionsSpec: a session admits Steve"
	SignedIn.by_session(admitted)
}

## The route `method` and `path` choose in the first start's directory.
route_of : Str, Str -> Route.Choice
route_of = |method, path|
	Route.choose({
		method: method.to_utf8(),
		path: path.to_utf8(),
		directory: FirstStart.first_directory,
	})

## Whether `actor` is refused `method` and `path` for its session's origin.
is_refused_by_origin : SignedIn.Actor, (Str, Str) -> Bool
is_refused_by_origin = |actor, (method, path)|
	FullSessionRoutes.refusal_for({ choice: route_of(method, path), actor }) == StartedByDeviceCode

# A session started by a device code: a fourth part, `d` and its device
# key's number, in its cookie, and a mark with the number in what it is
# signed over, so no two keys' sessions, nor an ordinary one, share a
# signature; read back as such, and any other fourth part is no session,
# a bare `d` (a session from before device keys) among them.
## A code's session's cookie ends in `d` and its device key's number.
expect
	Session.cookie_value({
		id: UserId.chat_owner,
		signed_at,
		origin: code_origin,
		mac: List.repeat(0, 32),
	})
		== "MQ.1700000000.AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA.d1"

## A code's session signs over a mark naming its device key's number.
expect
	Session.signed_bytes({
		id: UserId.chat_owner,
		signed_at,
		origin: code_origin,
		material: material_of("$2b$10$x"),
	})
		== "1\n1700000000\nby-device-code 1\n$2b$10$x".to_utf8()

## Sessions of two device keys sign over different bytes.
expect {
	key_two = DeviceKey.Id.from_str("2") ?? crash "DeviceSessionsSpec: a key's number"
	bytes_of = |origin| Session.signed_bytes({
		id: UserId.chat_owner,
		signed_at,
		origin,
		material: material_of("h"),
	})
	bytes_of(code_origin) != bytes_of(ByDeviceCode(key_two))
}

## A code's session and an ordinary one sign over different bytes.
expect
	Session.signed_bytes({
		id: UserId.chat_owner,
		signed_at,
		origin: code_origin,
		material: material_of("h"),
	})
		!= Session.signed_bytes({
			id: UserId.chat_owner,
			signed_at,
			origin: Ordinary,
			material: material_of("h"),
		})

## A code's session reads back as started by its device code.
expect steve_by(code_origin).session_origin() == code_origin

## An ordinary session reads back as ordinary.
expect steve_by(Ordinary).session_origin() == Ordinary

## A cookie with any other fourth part, a bare `d` included, is no session.
expect
	["x", "dd", "D", "", "d", "d0", "d01", "dx", "D1", "d1x", "d4294967296"].all(
		|fourth| {
			value = "MQ.1700000000.AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA.${fourth}"
			header = "${Session.cookie_name}=${value}".to_utf8()
			Session.claim_from_cookie_header(header).map_ok(|_| {}) == Err(BadSession)
		},
	)

# Such a session may not hand out a credential or take one from the human's
# other devices: link GitHub, by its button or through GitHub; make, invite
# or revoke for an agent; invite a human or invite one again; make or cancel
# a code; sign the other devices out; use the channels' admin pages,
# create a channel or add or remove its members. It reads and posts as any session
# does. An ordinary session may do all of it, and no
# one is left to the routes' own refusals.
## The routes a session started by a code may not use.
full_session_routes : List((Str, Str))
full_session_routes = [
	("POST", "/login/github/link"),
	("GET", "/login/github/start"),
	("GET", "/login/github"),
	("POST", "/agents"),
	("POST", "/agents/2/invites"),
	("POST", "/agents/2/invites/1/revoke"),
	("POST", "/agents/2/keys/1/revoke"),
	("POST", "/invites"),
	("POST", "/invites/2/again"),
	("POST", "/devices"),
	("POST", "/devices/cancel"),
	("POST", "/devices/sign-out-others"),
	("GET", "/channels"),
	("POST", "/channels"),
	("GET", "/channels/general"),
	("POST", "/channels/general/members/2/add"),
	("POST", "/channels/general/members/2/remove"),
]

## Routes every session may use.
any_session_routes : List((Str, Str))
any_session_routes = [
	("GET", "/chat"),
	("GET", "/chat/dm/1_1/plans"),
	("POST", "/chat/dm/1_1/plans"),
	("POST", "/chat/dm/1_1/plans/react"),
	("GET", "/chat/msg/plans_1"),
	("GET", "/chat/msg/general.plans_1"),
	("GET", "/invites"),
	("GET", "/agents"),
	("GET", "/devices"),
	("POST", "/logout"),
	("GET", "/login"),
]

## Steve on a device a code signed in.
on_phone : SignedIn.Actor
on_phone = SignedIn(steve_by(code_origin))

## A code's session is refused every route that hands out or takes a credential.
expect full_session_routes.all(|route| is_refused_by_origin(on_phone, route))

## A code's session may use the routes every session may.
expect any_session_routes.all(|route| !is_refused_by_origin(on_phone, route))

## An ordinary session, and no session, is refused no route for its origin.
expect
	List.concat(full_session_routes, any_session_routes).all(
		|route| !is_refused_by_origin(
			SignedIn(steve_by(Ordinary)),
			route,
		) and !is_refused_by_origin(Anonymous, route),
	)

## A code's session is no full session.
expect steve_by(code_origin).check_full_session() == Err(StartedByDeviceCode)

## An ordinary session is a full session.
expect steve_by(Ordinary).check_full_session() == Ok({})

# The session generation: none, 0, is the material as it was, so no session
# ends until a human signs their other devices out; each one after is other
# bytes, which no hash or word holds.
## Generation 0 signs over the material as it was.
expect material_of("h").with_generation(0).bytes_to_sign() == "h".to_utf8()

## Generation 1 adds its line to the bytes signed.
expect material_of("h").with_generation(1).bytes_to_sign() == "h\ngeneration 1".to_utf8()

## Two generations sign over different bytes.
expect
	material_of("h").with_generation(1).bytes_to_sign()
		!= material_of("h").with_generation(2).bytes_to_sign()

# A device named by its `User-Agent`, as coarsely as a browser's family and
# a system's: Edge and Opera, which say Chrome too, as themselves; an iPad,
# which says Mac, as iOS; anything unknown, as the other of each.
## The words for the device a `User-Agent` names.
device_text : Str -> Str
device_text = |header| {
	device = DeviceSignIns.device_of_user_agent(header.to_utf8())
	DeviceSignIns.device_words(device)
}

## Each `User-Agent` names its device as coarsely as its families.
expect
	[
		(
			"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
			"Safari on iOS",
		),
		(
			"Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/120.0 Mobile/15E148 Safari/604.1",
			"Chrome on iOS",
		),
		(
			"Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36",
			"Chrome on Android",
		),
		(
			"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36 Edg/120.0",
			"Edge on Windows",
		),
		(
			"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
			"Safari on macOS",
		),
		(
			"Mozilla/5.0 (X11; Linux x86_64; rv:121.0) Gecko/20100101 Firefox/121.0",
			"Firefox on Linux",
		),
		(
			"Mozilla/5.0 (X11; CrOS x86_64 15633.69.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/119.0 Safari/537.36 OPR/105.0",
			"Opera on ChromeOS",
		),
		("curl/8.5.0", "a browser on another system"),
		("", "a browser on another system"),
	].all(|(header, words)| device_text(header) == words)

# The list: the newest first, at most ten, and the eleventh oldest gone; its
# file read back as written, and any other line is damaged.
## A sign-in at `second` from Safari on iOS.
sign_in_from_safari : I64 -> DeviceSignIns.SignIn
sign_in_from_safari = |second| {
	at: Timestamp.at_second(second),
	device: { browser: Safari, system: IPhone },
}

## Eleven sign-ins keep the newest ten, newest first.
expect {
	eleven = List.from_iter(I64.to(1, 11)).fold(
		[],
		|kept, second| DeviceSignIns.with_sign_in(kept, sign_in_from_safari(second)),
	)
	eleven.len() == 10
		and eleven.first() == Ok(sign_in_from_safari(11))
		and eleven.last() == Ok(sign_in_from_safari(2))
}

## Sign-ins written to their file read back the same.
expect {
	sign_ins = [
		sign_in_from_safari(20),
		{ at: Timestamp.at_second(10), device: { browser: OtherBrowser, system: OtherSystem } },
	]
	file = DeviceSignIns.sign_ins_to_file(sign_ins)
	file == "20 safari ios\n10 other other\n".to_utf8()
		and DeviceSignIns.sign_ins_from_file(file) == Ok(sign_ins)
}

## An empty sign-ins file holds no sign-ins.
expect DeviceSignIns.sign_ins_from_file([]) == Ok([])

## A sign-in line with a word missing, extra or unknown is `Damaged`.
expect
	[
		"20 safari",
		"20 safari ios x",
		"x safari ios",
		"20 netscape ios",
		"20 safari beos",
		"20  safari ios",
	].all(|line| DeviceSignIns.sign_ins_from_file("${line}\n".to_utf8()) == Err(Damaged))

## A sign-ins file with an empty line anywhere is `Damaged`, as
## `sign_ins_to_file` never writes one.
expect
	[
		"\n",
		"\n20 safari ios\n",
		"20 safari ios\n\n10 other other\n",
		"20 safari ios\n\n",
	].all(|text| DeviceSignIns.sign_ins_from_file(text.to_utf8()) == Err(Damaged))

## A sign-ins file whose last line has no line feed is `Damaged`.
expect
	["20 safari ios", "20 safari ios\n10 other other"].all(
		|text| DeviceSignIns.sign_ins_from_file(text.to_utf8()) == Err(Damaged),
	)

# The page: the sign-ins listed, each when and from what, or a line saying
# there are none; the button that signs every other device out, under the
# id the notice of a new device links to.
## The device code page for Steve with `sign_ins`, as a test reads it.
page_with : List(DeviceSignIns.SignIn) -> Str
page_with = |sign_ins|
	Str.from_utf8_lossy(
		DeviceCodePage.page({
			viewer: SignedIn.dangerously_assume(steve.as_user()),
			shown: Status(NoCode),
			sign_ins,
			sign_in_url: "https://chat.example.com/login",
		}).to_utf8(),
	)

## The device code page lists a sign-in by when and from what.
expect
	page_with([sign_in_from_safari(0)]).contains(
		"<li><time datetime=\"1970-01-01T00:00:00Z\">1970-01-01T00:00:00Z</time>: Safari on iOS</li>",
	)

## The device code page says so when no device has signed in.
expect page_with([]).contains("No device has signed in with a code yet.")

## The device code page has the button that signs other devices out.
expect
	page_with([]).contains(
		"<form id=\"sign-out-others\" method=\"post\" action=\"/devices/sign-out-others\"><button>Sign out other devices</button></form>",
	)

## The notice of a new device links to that button.
expect
	Str.from_utf8_lossy(DeviceCodePage.new_device_frame).contains("<a href=\"/devices#sign-out-others\">")

# A device whose session a code started sees no button it couldn't use: on
# its device code page none that makes or cancels a code or signs other
# devices out, on its agents page none but the top bar's "Sign out", and a
# line saying why in each; a session started otherwise sees them all.
## The device code page for `viewer`, with a code waiting, as a test reads it.
devices_page_for : SignedIn -> Str
devices_page_for = |viewer|
	Str.from_utf8_lossy(
		DeviceCodePage.page({
			viewer,
			shown: Status(Waiting(signed_at)),
			sign_ins: [],
			sign_in_url: "https://chat.example.com/login",
		}).to_utf8(),
	)

## The agents page for `viewer`, the admin's, as a test reads it.
agents_page_for : SignedIn -> Str
agents_page_for = |viewer|
	Str.from_utf8_lossy(
		AgentsPage.agents({
			viewer,
			agents: Kept([]),
			shown: NoCode,
			github_link: LinkOffered,
		}).to_utf8(),
	)

## A code's session's device code page has none of its buttons, and says why.
expect {
	by_code = devices_page_for(steve_by(code_origin))
	!by_code.contains("action=\"/devices\"")
		and !by_code.contains("action=\"/devices/cancel\"")
		and !by_code.contains("action=\"/devices/sign-out-others\"")
		and by_code.contains("This device signed in with a code, so it can&#39;t make codes")
}

## An ordinary session's device code page has every button.
expect {
	ordinary = devices_page_for(steve_by(Ordinary))
	ordinary.contains("action=\"/devices\"")
		and ordinary.contains("action=\"/devices/cancel\"")
		and ordinary.contains("action=\"/devices/sign-out-others\"")
		and !ordinary.contains("This device signed in with a code, so it can&#39;t make codes")
}

## A code's session's agents page has no button but sign-out, and says why.
expect {
	by_code = agents_page_for(steve_by(code_origin))
	panel = by_code.split_on("</header>").drop_first(1)
	signs_out = by_code.contains("<form class=\"sign-out\" method=\"post\" action=\"/logout\"><button>Sign out</button></form>")
	signs_out and !Str.join_with(panel, "").contains("<button>") and by_code.contains("This device signed in with a code, so it can&#39;t manage agents")
}

## An ordinary session's agents page has its buttons.
expect {
	ordinary = agents_page_for(steve_by(Ordinary))
	ordinary.contains("<button>Make an agent</button>")
		and ordinary.contains("action=\"/login/github/link\"")
		and !ordinary.contains("This device signed in with a code, so it can&#39;t manage agents")
}
# After a reload, a waiting code is not shown again, and the page says how
# to see one.
## After a reload, the device code page says a code is shown only once.
expect devices_page_for(steve_by(Ordinary)).contains("It is shown only once; make a new code to see one.")

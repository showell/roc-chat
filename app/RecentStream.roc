## This module is Recent's live stream, as Gopher Chat's
## `/chat/recent/stream` was: each human's Recent page holds one stream on
## a bus key of its own (`bus_key`). Each message added to a conversation is sent, as its tile, to
## every human who may read it (`publish!`), the author included, each
## seeing it as their own page would ("You" for their own), and the page
## puts the tile at the top in place of the conversation's old one
## (app/recent.js). The viewer's own DM's tile is sent to them too, its
## label their own name, as Recent's page lists it: a message to yourself
## behaves like a message from anyone else.
##
## A page and its stream are two requests, and a message can land between
## them, so the stream opens from the second its page was drawn at: the
## page's newest tile's (`?since=<second>`, seconds since 1970, which
## app/recent.js reads off that tile's time, `0` for a page of no tiles).
## The stream first sends the tile of each conversation whose last message
## is dated at or after it, oldest first, then goes live. Each tile is an
## event whose id is its message's second, and a browser that reconnects says
## the last id it saw (`Last-Event-ID`), which wins, as a conversation's
## stream does (`ConversationStream`). Since a second is no message's
## number, a tile of that very second may come twice; the page shows a tile
## it already holds as it is. The Roc runs one call at a time and a message
## is dated by the clock as its call runs, so every message posted after the
## page is dated at or after its newest tile, unless the host's clock is
## set back. A stream that names no second, as a page left open across a
## deploy reconnects, opens live only (`LiveOnly`), rather than being
## refused: it misses what was posted while it was away, and keeps running.
import pf.Host
import pf.Http
import Ascii
import Clock
import HttpAnswer
import ConversationKey
import DateTime
import Sample
import UnvalidatedString
import RecentFeed
import Presence
import PresenceNotices
import RequestHeader
import Timestamp
import ServerSentEvent
import StreamHolder
import Transcript
import UserId
import Users

RecentStream :: [].{

	## The bus key of `viewer`'s Recent pages.
	bus_key : UserId -> List(U8)
	bus_key = |viewer| "/recent/${viewer.to_str()}".to_utf8()

	## Where a Recent stream starts: from a second, the tiles of that second
	## and after sent first, or live only, nothing sent first.
	StreamStart : [ResumeFrom(Timestamp), LiveOnly]

	## Where the reader's Recent stream starts: from the request's
	## `Last-Event-ID` when it is sent, else from its query's `since`, else
	## live only; or `BadSince` when the second named is not one.
	request_start : {
		query : List(U8),
		headers : List(Http.Header),
	} -> Try(RecentStream.StreamStart, [BadSince])
	request_start = |{ query, headers }|
		match RequestHeader.header_value(headers, "last-event-id") {
			Sent(id) => resume_from(id)
			Repeated => Err(BadSince)
			Unsent =>
				if query.is_empty() {
					Ok(LiveOnly)
				} else if query.starts_with(since_prefix) {
					resume_from(query.drop_first(since_prefix.len()))
				} else {
					Err(BadSince)
				}
		}

	## Why a stream's second is refused, in words.
	bad_since_words : Str
	bad_since_words =
		"The stream's second is not one: the seconds since 1970 in digits, with no leading 0."

	## The tile of each of `tiles` whose message is dated at or after
	## `since`, oldest first: what a stream resumed from `since` sends first.
	tiles_since : List(RecentFeed.Tile), Timestamp -> List(RecentFeed.Tile)
	tiles_since = |tiles, since|
		tiles
			.keep_if(|tile| is_dated_since(tile, since))
			.sort_with(|one, other| DateTime.compare(one.time, other.time))

	## `viewer`'s Recent stream: `first_tiles`, then each
	## tile `publish!` sends them, and what is sent to the viewer alone
	## (`Presence.viewer_stream_key`), the top bar's notices among it, as
	## Gopher Chat's Recent page heard its notify stream.
	response : { viewer : UserId, first_tiles : List(RecentFeed.Tile) } -> Http.Response
	response = |{ viewer, first_tiles }|
		HttpAnswer.stream({
			keys: [RecentStream.bus_key(viewer), Presence.viewer_stream_key(viewer)],
			holder: StreamHolder.user(viewer),
			backlog: first_tiles.join_map(RecentStream.frame),
		})

	## The event that carries `tile`: `tile`, its id its message's second,
	## its data the tile's HTML.
	frame : RecentFeed.Tile -> List(U8)
	frame = |tile|
		List.concat(
			"id: ${tile.time.to_timestamp().to_str()}\n".to_utf8(),
			ServerSentEvent.named_event({ name: "tile", html: RecentFeed.tile_html(tile) }),
		)

	## The tile `reader` sees for the conversation `key` whose last message is
	## now `latest`, its users `users`, the humans of `online_humans` online;
	## or `NoTile` for no human. The reader's own DM is labelled with their
	## own name.
	reader_tile : {
		key : ConversationKey,
		reader : UserId,
		users : Users,
		latest : Transcript.LatestMessage,
		online_humans : List(UserId),
	} -> [Tile(RecentFeed.Tile), NoTile]
	reader_tile = |{ key, reader, users, latest, online_humans }|
		match users.user(reader) {
			Ok(user) => {
				label =
					match key.place().which() {
						Channel(name) => Ok("#${name.to_str()}")
						Dm(pair) =>
							match pair.members().drop_if(|member| member == reader) {
								[other, ..] =>
									users.user(other)
										.map_ok(|found| found.name().to_str())
										.map_err(|_| NoTile)
								[] => Ok(user.name().to_str())
							}
					}
				match (user.role(), label) {
					(Human, Ok(text)) => Tile(
						RecentFeed.tile({
							key,
							label: text,
							latest,
							reader,
							viewer: user.name(),
							online_humans,
						}),
					)
					_ => NoTile
				}
			}
			Err(NoSuchUser) => NoTile
		}

	## The conversation `key`'s new last message, `latest`, sent as its tile to
	## each of `readers`, everyone who may read it, found among `users`. A
	## DM's tile says whether its other human is online, as the page does.
	publish! : {
		key : ConversationKey,
		readers : List(UserId),
		users : Users,
		latest : Transcript.LatestMessage,
	} => {}
	publish! = |{ key, readers, users, latest }| {
		online_humans =
			match key.place().which() {
				Dm(pair) =>
					PresenceNotices.load_online_humans!({
						humans: pair.members(),
						now: Clock.read_clock!({}),
					})
				Channel(_) => []
			}
		for reader in readers {
			match RecentStream.reader_tile({ key, reader, users, latest, online_humans }) {
				Tile(tile) => Host.publish_bytes_to_streams_on_key!(
					RecentStream.bus_key(reader),
					RecentStream.frame(tile),
				)
				NoTile => {}
			}
		}
	}
}

since_prefix : List(U8)
since_prefix = "since=".to_utf8()

## Whether `tile`'s message is dated at or after the second `since`.
is_dated_since : RecentFeed.Tile, Timestamp -> Bool
is_dated_since = |tile, since|
	tile.time.to_timestamp().to_seconds_since_epoch() >= since.to_seconds_since_epoch()

## A stream resumed from the second `bytes` spell (`second_of`).
resume_from : List(U8) -> Try(RecentStream.StreamStart, [BadSince])
resume_from = |bytes| second_of(bytes).map_ok(|since| ResumeFrom(since))

## The second `bytes` spell: `0`, or the digits of a later second a time
## can name, with no leading `0`, so a second has one spelling.
second_of : List(U8) -> Try(Timestamp, [BadSince])
second_of = |bytes| {
	seconds =
		if bytes == ['0'] {
			0
		} else {
			Ascii.canonical_number(bytes, { most_digits: 12 }) ? |NotCanonical| BadSince
		}
	moment = Timestamp.at_second(seconds.to_i64_wrap())
	match DateTime.from_timestamp(moment) {
		Ok(_) => Ok(moment)
		Err(OutOfRange) => Err(BadSince)
	}
}

# ── tests
## The conversation at `path` in the sample directory with its default
## channel, `general`.
key_at : Str -> ConversationKey
key_at = |path|
	ConversationKey.from_url_path({
		path: UnvalidatedString.from_utf8(path.to_utf8()) ?? crash "RecentStream's tests: a path is UTF-8",
		directory: Sample.with_default_channel(Sample.directory),
	}).map_ok(|found| found.key) ?? crash "RecentStream's tests: a conversation's path"

## Steve's message saying "Hello", as a tile reads it.
hello : Transcript.LatestMessage
hello = {
	author: Sample.steve.author(),
	time: DateTime.from_str("2026-11-02T19:11:32Z") ?? crash "RecentStream's tests: a time",
	markdown: "Hello",
}

## What `reader`, the sample's user of that name, is sent for `hello` at
## `path`: the tile's label and who, or `none`.
sent_to : Str, Str -> Str
sent_to = |path, reader|
	match RecentStream.reader_tile({
		key: key_at(path),
		reader: Sample.user(reader).id(),
		users: Sample.directory.users(),
		latest: hello,
		online_humans: [],
	}) {
		Tile(tile) => "${tile.label} ${tile.who}"
		NoTile => "none"
	}

## The author of a DM's message sees its tile labelled with the other
## human's name, and "You" as its author.
expect sent_to("/chat/dm/1_2/plans", "Steve") == "Apoorva You"

## The other human of a DM sees its tile labelled with the author's name.
expect sent_to("/chat/dm/1_2/plans", "Apoorva") == "Steve Steve"

## A channel's tile is labelled with its `#` name.
expect sent_to("/chat/channel/general/plans", "Apoorva") == "#general Steve"

## An agent is sent no tile.
expect sent_to("/chat/channel/general/plans", "CC") == "none"

## The reader's own DM's tile is labelled with their own name.
expect sent_to("/chat/dm/1_1/plans", "Steve") == "Steve You"

## Each viewer's bus key.
expect RecentStream.bus_key(UserId.chat_owner) == "/recent/1".to_utf8()

## A stream that catches up no tiles, a live-only one among them, sends
## nothing first, and is held on the viewer's Recent key and their own.
expect {
	response = RecentStream.response({ viewer: UserId.chat_owner, first_tiles: [] })
	response.kind == Stream
		and response.body == []
		and response.stream_keys == ["/recent/1".to_utf8(), "/viewers/1".to_utf8()]
}

## A tile's event: its id its message's second, named `tile`, its data the
## tile's HTML.
expect
	Str.from_utf8_lossy(
		RecentStream.frame({
			key: key_at("/chat/dm/1_2/plans"),
			label: "Apoorva",
			person: NoPerson,
			time: hello.time,
			who: "You",
			excerpt: "",
		}),
	).starts_with("id: 1793646692\nevent: tile\ndata: <a class=\"recent-tile\" href=\"/chat/dm/1_2/plans\">")

## Where a request with `query` and `headers` (name, value) starts its
## stream.
since_by : Str, List((Str, Str)) -> Try(RecentStream.StreamStart, _)
since_by = |query, headers|
	RecentStream.request_start({
		query: query.to_utf8(),
		headers: headers.map(|(name, value)| { name: name.to_utf8(), value: value.to_utf8() }),
	})

## The second a request's stream resumes from: the query's, and the
## Last-Event-ID's, which wins; `0`, and a refusal of each wrong spelling.
expect {
	since_by("since=1793646692", []) == Ok(ResumeFrom(Timestamp.at_second(1793646692)))
		and since_by("since=0", []) == Ok(ResumeFrom(Timestamp.at_second(0)))
		and since_by("since=5", [("Last-Event-ID", "9")]) == Ok(ResumeFrom(Timestamp.at_second(9)))
		and since_by("", [("last-event-id", "9")]) == Ok(ResumeFrom(Timestamp.at_second(9)))
		and [
			"since=",
			"since=07",
			"since=-1",
			"since=1x",
			"since=999999999999",
			"after=5",
			"since=5&x=1",
		].all(|query| since_by(query, []) == Err(BadSince))
		and since_by("since=5", [("Last-Event-ID", "x")]) == Err(BadSince)
		and since_by("since=5", [("Last-Event-ID", "9"), ("Last-Event-ID", "9")]) == Err(BadSince)
}

## A stream that names no second, neither `?since` nor a Last-Event-ID, as
## a page left open across a deploy reconnects, is not refused: it opens
## live only, sending nothing first.
expect since_by("", []) == Ok(LiveOnly)

## A tile of the conversation at `path` for Steve, its message of `second`
## and saying `words`.
tile_at : {
	path : Str,
	second : I64,
	words : Str,
} -> RecentFeed.Tile
tile_at = |{ path, second, words }|
	match RecentStream.reader_tile({
		key: key_at(path),
		reader: Sample.steve.id(),
		users: Sample.directory.users(),
		latest: {
			author: Sample.steve.author(),
			time: DateTime.from_timestamp(Timestamp.at_second(second)) ?? crash "RecentStream's tests: a time",
			markdown: words,
		},
		online_humans: [],
	}) {
		Tile(tile) => tile
		NoTile => crash "RecentStream's tests: Steve sees a tile"
	}

## Issue #3: a message posted after Steve's Recent page was drawn, and
## before its stream opened, is in the stream's first send. The page's
## newest tile is of second 100, so its stream opens from 100; the message
## landed in second 101. The tile of second 90, older than the page, is
## not sent again; one of second 100 itself may be, oldest first.
expect {
	on_page = tile_at({
		path: "/chat/channel/general/plans",
		second: 90,
		words: "Seen",
	})
	newest_on_page = tile_at({
		path: "/chat/dm/1_2/plans",
		second: 100,
		words: "Newest",
	})
	landed_between = tile_at({
		path: "/chat/channel/general/news",
		second: 101,
		words: "Between",
	})
	body = RecentStream.response({
		viewer: UserId.chat_owner,
		first_tiles: RecentStream.tiles_since(
			[landed_between, newest_on_page, on_page],
			Timestamp.at_second(100),
		),
	}).body
	body == List.concat(RecentStream.frame(newest_on_page), RecentStream.frame(landed_between))
}

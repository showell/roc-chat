## This module answers Recent's route (`Route` lists it). `RecentFeed`
## decides what is shown; this module reads, for each conversation of each
## place Recent lists (Browse's, the reader's own DM among them), its
## transcript's last message
## (`Transcript.latest_message`, which reads the last record alone), and
## answers. A conversation with no messages yet has no tile.
##
## A Recent page holds a live stream (`RecentStream`), which this module
## opens too, from the second the page stands at: it reads the tiles again,
## as the page does, so a message posted between the page and its stream is
## sent first.
##
## Both routes are a human's, by their own session: a key is refused, as
## Browse refuses one.
import pf.Http
import Browse
import BrowseRoute
import Clock
import ConversationKey
import Directory
import FileFacts
import HttpAnswer
import Name
import PageKit
import PresenceNotices
import RecentFeed
import RecentStream
import SignedIn
import Transcript
import TranscriptFiles
import UserId

RecentRoute :: [].{

	## A GET of Recent, for `acting`.
	show! : { acting : SignedIn, directory : Directory } => Http.Response
	show! = |{ acting, directory }|
		answer_with_tiles!({
			acting,
			directory,
			answer: |tiles|
				HttpAnswer.page(
					200,
					RecentFeed.page({ viewer: acting, tiles: RecentFeed.newest_first(tiles) }),
				),
		})

	## A GET of Recent's stream, for `acting`, from where the request starts
	## it (`query` and `headers`, read by `RecentStream.request_start`): from
	## a second, the tiles of that second and after, then each tile
	## `RecentStream.publish!` sends them; or, naming no second, live only,
	## as a page left open across a deploy reconnects, reading no tiles.
	open_stream! : {
		acting : SignedIn,
		directory : Directory,
		query : List(U8),
		headers : List(Http.Header),
	} => Http.Response
	open_stream! = |{ acting, directory, query, headers }|
		match (acting.human_in_session(), RecentStream.request_start({ query, headers })) {
			(Err(_), _) => key_refusal
			(Ok(_), Err(BadSince)) =>
				HttpAnswer.page(
					400,
					PageKit.notice({ title: "Bad stream", text: RecentStream.bad_since_words }),
				)
			(Ok(reader), Ok(LiveOnly)) =>
				RecentStream.response({ viewer: reader.as_user().id(), first_tiles: [] })
			(Ok(reader), Ok(ResumeFrom(since))) =>
				answer_with_tiles!({
					acting,
					directory,
					answer: |tiles| RecentStream.response({
						viewer: reader.as_user().id(),
						first_tiles: RecentStream.tiles_since(tiles, since),
					}),
				})
		}

	## The last message of the conversation `key`, or `NoMessages` when it has
	## no transcript or an empty one; unless the read failed, or the last
	## message is not one the chat writes. A conversation's sidebar orders by
	## it too (`ConversationRoute`).
	load_latest_message! : ConversationKey => Try(
		[NoMessages, Latest(Transcript.LatestMessage)],
		[Unreadable(ConversationKey), FileSystem(FileFacts.Fault)],
	)
	load_latest_message! = |key|
		match TranscriptFiles.read_transcript!(key) ? |fault| FileSystem(fault) {
			NoFile => Ok(NoMessages)
			File(utf8) => Transcript.latest_message(utf8).map_err(|Unreadable| Unreadable(key))
		}
}

## `answer` of the tile of each conversation `acting` may read that has a
## message, as they see it; unless they are no human in their own session,
## or a read failed, or a last message is not one the chat writes. Recent's
## page and its stream read the tiles so, so the two can't disagree.
answer_with_tiles! : {
	acting : SignedIn,
	directory : Directory,
	answer : List(RecentFeed.Tile) -> Http.Response,
} => Http.Response
answer_with_tiles! = |{ acting, directory, answer }|
	match (acting.human_in_session(), Browse.places_for({ acting, directory })) {
		(Ok(reader), Ok(places)) => {
			humans = directory.users().to_list().keep_oks(|user| user.as_human())
			online_humans = PresenceNotices.load_online_humans!({
				humans: humans.map(|human| human.id()),
				now: Clock.read_clock!({}),
			})
			match load_tiles!({
				places,
				reader: reader.as_user().id(),
				viewer: reader.as_user().name(),
				online_humans,
			}) {
				Ok(tiles) => answer(tiles)
				Err(Unreadable(key)) => HttpAnswer.page(
					500,
					PageKit.notice({
						title: "Failed",
						text: "The last message of ${key.url_path(Page)} is not one this chat writes.",
					}),
				)
				Err(FileSystem(fault)) => HttpAnswer.page(
					500,
					PageKit.notice({ title: "Failed", text: FileFacts.fault_words(fault) }),
				)
			}
		}
		_ => key_refusal
	}

## The tile of each conversation of `places` that has a message, as the
## human `reader`, named `viewer`, sees it, the humans of `online_humans`
## online; unless a read failed, or a last message is not one the chat
## writes.
load_tiles! : {
	places : List(Browse.ListedPlace),
	reader : UserId,
	viewer : Name,
	online_humans : List(UserId),
} => Try(List(RecentFeed.Tile), [Unreadable(ConversationKey), FileSystem(FileFacts.Fault)])
load_tiles! = |{ places, reader, viewer, online_humans }| {
	with_topics = BrowseRoute.load_place_topics!(places) ? |fault| FileSystem(fault)
	var $tiles = []
	for { label, place, topics } in with_topics {
		for topic in topics {
			key = ConversationKey.of({ place, topic })
			$tiles =
				match RecentRoute.load_latest_message!(key)? {
					Latest(latest) =>
						$tiles.append(
							RecentFeed.tile({
								key,
								label,
								latest,
								reader,
								viewer,
								online_humans,
							}),
						)
					NoMessages => $tiles
				}
		}
	}
	Ok($tiles)
}

## The 403 for a request with an API key.
key_refusal : Http.Response
key_refusal = HttpAnswer.page(
	403,
	PageKit.notice({ title: "Forbidden", text: "Recent is a human's, by their own session." }),
)

# ── tests
## A request with an API key is refused, a 403.
expect key_refusal.status == 403

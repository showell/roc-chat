## These are the tests of sign-up hardening's names and invites: a new
## human's name refused when reserved or a lookalike
## (`Directory.check_new_human_name`), a lapsed invitee's name freed
## (`LapsedInvitee`, `Directory.release_humans`).
import Directory
import HumanInvite
import HumanInvites
import LapsedInvitee
import Name
import Sample
import SecretHash
import SignedIn
import Timestamp
import UserId

NamesSpec :: [].{}

## The sample directory, with the default channel a new human starts in.
chat : Directory
chat = Sample.with_default_channel(Sample.directory)

## Whether `text` may be a new human's name in `chat`.
new_name : Str -> Try({}, [NameTaken, NameReserved, NameTooClose])
new_name = |text| chat.check_new_human_name({ name: Sample.name(text), leaving: NoOne })

# Free names pass.
## Free names pass as a new human's.
expect [
	"Zoe",
	"Bob",
	"Stephen",
	"Apoorva Smith",
	"Steven",
	"Helen Help",
].all(|text| new_name(text) == Ok({}))
# A name another user or a channel has, in any case, is taken.
## A name another user or a channel has, in any case, is taken.
expect ["steve", "APOORVA", "cc", "General"].all(|text| new_name(text) == Err(NameTaken))
# Reserved words, in any case, spaced or looking alike, are reserved; and a
# reserved word is said before a lookalike.
## Reserved words and their lookalikes are reserved, before a lookalike.
expect
	[
		"Admin",
		"Administrator",
		"ROOT",
		"System",
		"Support",
		"Help",
		"Owner",
		"Moderator",
		"Mod",
		"Staff",
		"Security",
		"Roc Chat",
		"LC",
		"C C",
		"Adrnin",
		"Rnod",
		"Lc",
		"Admins",
	]
		.all(|text| new_name(text) == Err(NameReserved))
# Admin is off limits anywhere in a name (Steve, 2026-11-20), as any one of
# its words, lookalikes included.
## Admin anywhere in a name, as any of its words, is reserved.
expect ["Chat Admin", "Chat AdmIn", "Our Sysadmin", "Chat Administrator"].all(|text| new_name(text) == Err(NameReserved))
# `Adm1n` is no name, as a name holds no digit; asked for at an invite, it is
# refused before any rule of names is asked.
## `Adm1n` is no name, as a name holds no digit.
expect Name.from_str("Adm1n") == Err(ForbiddenCharacter)

## An invite for `Adm1n` is refused.
expect
	HumanInvites.invite(
		chat,
		{
			acting: SignedIn.dangerously_assume(Sample.steve),
			body: "name=Adm1n".to_utf8(),
			open: 0,
		},
	).is_err()
# The owner's name is matched whole, never by its words (Steve, 2026-11-20:
# "Allow Steve and Howell separately. Steve is a super common name."): beside
# an owner named Steve Howell, Steve alone and Howell alone are free, and the
# owner's full name, or a lookalike of it, is not.
## Beside an owner named Steve Howell, Steve and Howell are free, his name not.
expect {
	howell = Sample.with_default_channel(Directory.with_founder(Sample.name("Steve Howell")))
	asked = |text| howell.check_new_human_name({ name: Sample.name(text), leaving: NoOne })
	asked("Steve") == Ok({})
		and asked("Howell") == Ok({})
		and asked("Steve Howell") == Err(NameTaken)
		and asked("Steve HoweII") == Err(NameTooClose)
}
# A name that looks like a user's or a channel's is too close: accents,
# spaces, i for l, rn for m and vv for w.
## Accents, spaces and lookalike letters of a held name are too close.
expect [
	"Stéve",
	"Stève",
	"Ste ve",
	"Apoórva",
	"Apo orva",
	"Generai",
	"Genera I",
].all(|text| new_name(text) == Err(NameTooClose))

## Lookalikes of a new human's name (rn, vv, l, ii) are too close.
expect {
	with_one_more = (chat.add_new_human(Sample.name("Mia Wall")) ?? crash "NamesSpec: Mia's name is free").directory
	["Rnia Wall", "Mia Vvall", "Mla Wall", "Mia Waii"].all(
		|text| with_one_more.check_new_human_name({
			name: Sample.name(text),
			leaving: NoOne,
		}) == Err(NameTooClose),
	)
}
# The rules hold where a new human is made: an invite and a sign-up.
## A new account named like Steve is too close.
expect chat.add_new_human(Sample.name("Stéve")).map_ok(|_| {}) == Err(NameTooClose)

## A new account named Admin is reserved.
expect chat.add_new_human(Sample.name("Admin")).map_ok(|_| {}) == Err(NameReserved)

## An invite named like Steve is too close.
expect
	HumanInvites.invite(
		chat,
		{
			acting: SignedIn.dangerously_assume(Sample.steve),
			body: "name=St%C3%A9ve".to_utf8(),
			open: 0,
		},
	).map_ok(|_| {})
		== Err(NameTooClose)

## An invite named Support is reserved.
expect
	HumanInvites.invite(
		chat,
		{
			acting: SignedIn.dangerously_assume(Sample.steve),
			body: "name=Support".to_utf8(),
			open: 0,
		},
	).map_ok(|_| {})
		== Err(NameReserved)
# A human renaming keeps clear of others, but their own name is theirs: a
# lookalike of it passes.
## A human may rename to a lookalike of their own name.
expect chat.rename_human({
	human: Sample.human("Apoorva"),
	name: Sample.name("Apo orva"),
}).map_ok(|_| {}) == Ok({})

## A human may not rename to a lookalike of another's name.
expect chat.rename_human({
	human: Sample.human("Apoorva"),
	name: Sample.name("Stéve"),
}).map_ok(|_| {}) == Err(NameTooClose)

## A human may not rename to a reserved word.
expect chat.rename_human({
	human: Sample.human("Apoorva"),
	name: Sample.name("Root"),
}).map_ok(|_| {}) == Err(NameReserved)
# Existing names are never judged: a stored directory holding lookalikes
# reads, and the admin's agents and channels keep their own rules.
## A stored directory holding lookalikes reads.
expect {
	both = (Sample.directory.add_human(Sample.name("Stéve")) ?? crash "NamesSpec: a free key").directory
	Directory.from_stored({ users: both.users(), channels: both.channels() }).is_ok()
}

## The admin's agent may be named Admin.
expect
	Sample.directory.add_agent({ name: Sample.name("Admin"), owner: Sample.human("Steve") }).is_ok()

# ── Lapsed invitees
## Invite `number`, made at 0 by Steve: it expires at 604800.
invite_made : U64 -> HumanInvite
invite_made = |number|
	HumanInvite.make({
		id: HumanInvite.Id.from_str(number.to_str()) ?? crash "NamesSpec: an invite's number",
		hash: SecretHash.of_digest(List.repeat(number.to_u8_wrap(), 32)),
		now: Timestamp.at_second(0),
		by: UserId.chat_owner,
	})

## `invite` spent.
spend : HumanInvite -> HumanInvite
spend = |invite| HumanInvite.from_facts(invite.id(), { ..invite.to_facts(), state: Spent })

## A human Steve invited, never joined, with invite 1, at `now`.
lapsed_at : I64 -> LapsedInvitee.Facts
lapsed_at = |second| {
	inviter: InvitedBy(UserId.chat_owner),
	invites: [invite_made(1)],
	password: NoPassword,
	github: NotLinked,
	now: Timestamp.at_second(second),
}

# Lapsed from the second the invite expires, and not a second before.
## Lapsed at the second the invite expires.
expect LapsedInvitee.is_lapsed(lapsed_at(604800))

## Lapsed long after it expires.
expect LapsedInvitee.is_lapsed(lapsed_at(999999))

## Not lapsed a second before it expires.
expect !LapsedInvitee.is_lapsed(lapsed_at(604799))

## Not lapsed when it is made.
expect !LapsedInvitee.is_lapsed(lapsed_at(0))
# Never one who wasn't invited, has a password or GitHub, has no invite yet,
# or joined once.
## Never lapsed when not invited.
expect !LapsedInvitee.is_lapsed({ ..lapsed_at(604800), inviter: NoInviter })

## Never lapsed with a password.
expect !LapsedInvitee.is_lapsed({ ..lapsed_at(604800), password: HasPassword })

## Never lapsed with GitHub linked.
expect !LapsedInvitee.is_lapsed({ ..lapsed_at(604800), github: Linked })

## Never lapsed with no invite yet.
expect !LapsedInvitee.is_lapsed({ ..lapsed_at(604800), invites: [] })

## Never lapsed with a spent invite.
expect !LapsedInvitee.is_lapsed({ ..lapsed_at(604800), invites: [spend(invite_made(1))] })

## Never lapsed when any invite was spent.
expect !LapsedInvitee.is_lapsed({
	..lapsed_at(604800),
	invites: [invite_made(1), spend(invite_made(2))],
})
# An invite made again, still open, keeps them; once it expires too, lapsed.
## An invite made again keeps them, until it expires too.
expect {
	again =
		HumanInvite.make({
			id: HumanInvite.Id.from_str("2") ?? crash "NamesSpec: a number",
			hash: SecretHash.of_digest(List.repeat(9, 32)),
			now: Timestamp.at_second(604800),
			by: UserId.chat_owner,
		})
	facts = { ..lapsed_at(604800), invites: [invite_made(1), again] }
	!LapsedInvitee.is_lapsed(facts) and LapsedInvitee.is_lapsed({
		..facts,
		now: Timestamp.at_second(1209600),
	})
}

# Releasing Zoe frees her name, takes her out of the default channel, and
# leaves the counter of ids where it was.
## Releasing Zoe frees her name and her place, and keeps the counter.
expect {
	with_zoe = chat.add_new_human(Sample.name("Zoe")) ?? crash "NamesSpec: Zoe's name is free"
	zoe = with_zoe.user.as_human() ?? crash "NamesSpec: Zoe is a human"
	before = with_zoe.directory.check_new_human_name({ name: Sample.name("Zoë"), leaving: NoOne })
	released =
		with_zoe.directory.release_humans([zoe]) ?? crash "NamesSpec: Zoe is neither the founder nor an owner"
	before
		== Err(NameTooClose)
		and with_zoe.directory.humans_alike_list(Sample.name("ZOË")) == [zoe]
		and released.directory.users().user(zoe.id()) == Err(NoSuchUser)
		and released.changed.map(|channel| channel.members_bytes()) == ["1\n".to_utf8()]
		and released.directory.check_new_human_name({
			name: Sample.name("Zoe"),
			leaving: NoOne,
		}) == Ok({})
		and released.directory.users().next_id() == with_zoe.directory.users().next_id()
		and released.directory.add_new_human(Sample.name("Zoe")).is_ok()
}

# An invite is expired from its expiry's second on, never a second before,
# and a spent one never.
## An invite is not expired a second before its expiry.
expect !invite_made(1).is_expired(Timestamp.at_second(604799))

## An invite is expired at its expiry's second.
expect invite_made(1).is_expired(Timestamp.at_second(604800))

## A spent invite never expires.
expect !spend(invite_made(1)).is_expired(Timestamp.at_second(999999))
# A lapsed invitee beside a lookalike who is not lapsed frees nothing: with
# the lapsed one released, the name is still too close to the other's, so
# no release is planned (`NameRelease.plan_release!` keeps the directory as
# it was, and writes nothing).
## A lapsed invitee beside a lookalike who isn't frees nothing.
expect {
	with_zoe = chat.add_new_human(Sample.name("Zoe")) ?? crash "NamesSpec: Zoe's name is free"
	lapsed = with_zoe.user.as_human() ?? crash "NamesSpec: Zoe is a human"
	both = (with_zoe.directory.add_human(Sample.name("Zoé")) ?? crash "NamesSpec: a free key").directory
	released = both.release_humans([lapsed]) ?? crash "NamesSpec: Zoe is neither the founder nor an owner"
	both.humans_alike_list(Sample.name("Zoe")).len() == 2
		and released.directory.check_new_human_name({
			name: Sample.name("Zoe"),
			leaving: NoOne,
		}) == Err(NameTooClose)
}

# The refusals' statuses and words.
## The refusals' statuses and words.
expect {
	reserved = HumanInvites.refusal_notice(NameReserved)
	too_close = HumanInvites.refusal_notice(NameTooClose)
	reserved.status == 409
		and reserved.said.contains("reserved")
		and too_close.status == 409
		and too_close.said.contains("too close")
}

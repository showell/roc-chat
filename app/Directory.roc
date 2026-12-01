## This module holds the chat's users and channels together, because they
## share one namespace: no human, agent or channel may take a name that
## another already has, in any case. Each way in refuses such a name with
## `NameTaken`, so a directory holding two names that differ only in case
## can't be built.
##
## The directory checks names, and that every channel's member is one of
## its users (`check_whole`, which `from_stored` and every way that adds a
## member or takes a user away end in). What each kind keeps besides
## (ids, the founder and owners, members) is checked by `Users` and
## `Channels`. So no way in builds a directory `from_stored` would refuse.
## It also finds the place a channel's name or a DM's pair names (`place`),
## since only the directory knows which channels and humans exist.
import Admin
import ChannelName
import Channels
import Dm
import Name
import NameSkeleton
import Place
import SignUpLimits
import UserId
import UserPair
import Users

Directory :: {
	users : Users,
	channels : Channels,
	keys : Set(Name.Key),
}.{

	## What adding a user gives: the directory that holds them, and the user.
	Addition : { directory : Directory, user : Users.User }

	## The directory after a channel was created in it, and the channel.
	Created : { directory : Directory, channel : Channels.Channel }

	## What making a new human's account gives: the directory that holds them,
	## the human, and the default channel, which they are in.
	NewHuman : {
		directory : Directory,
		user : Users.User,
		channel : Channels.Channel,
	}

	## The chat's directory at the start, when the only user is the founder:
	## the first human, id 1, named `name`. It holds no channels.
	with_founder : Name -> Directory
	with_founder = |name|
		Directory.(
			{
				users: Users.with_founder(name),
				channels: Channels.empty,
				keys: Set.empty().insert(name.key()),
			},
		)

	## The directory with a human named `name` added, and that human. The
	## users are asked first, so a full directory answers `Full` even when
	## the name is also taken.
	add_human : Directory, Name -> Try(Directory.Addition, [Full, NameTaken])
	add_human = |directory, name| {
		grown = directory.users().add_human(name)?
		admit_new_user(directory, grown)
	}

	## The directory with a new human's account, named `name`: `add_human`, and
	## them in the default channel (`Channels.add_new_human`), so the chat has
	## a page for them. This is how a sign-up or an invite makes a human, so
	## a chat at its most accounts (`SignUpLimits.check_room`) refuses first,
	## with `SignUpsPaused`; then the name is held to a new human's rules
	## (`check_new_human_name`).
	add_new_human : Directory,
	Name -> Try(
		Directory.NewHuman,
		[SignUpsPaused, Full, NameTaken, NameReserved, NameTooClose, NoDefaultChannel],
	)
	add_new_human = |directory, name| {
		_ = SignUpLimits.check_room(directory.users()) ? |ChatFull| SignUpsPaused
		addition = directory.add_human(name)?
		directory.check_new_human_name({ name, leaving: NoOne })?
		human =
			addition.user.as_human() ?? crash "Directory.add_new_human: add_human makes a human"
		Directory.(with_human) = addition.directory
		joined = with_human.channels.add_new_human(human)?
		Ok({
			directory: Directory.({ ..with_human, channels: joined.channels }),
			user: addition.user,
			channel: joined.channel,
		})
	}

	## The directory with an agent named `name`, owned by `owner`, added,
	## and that agent. The users are asked first (`NoSuchOwner`, then
	## `Full`), and then the name.
	add_agent : Directory,
	{ name : Name, owner : Users.Human } -> Try(
		Directory.Addition,
		[NoSuchOwner, Full, NameTaken],
	)
	add_agent = |directory, { name, owner }| {
		grown = directory.users().add_agent({ name, owner })?
		admit_new_user(directory, grown)
	}

	## The directory with the human `human` named `name` instead, and that
	## human as renamed; unless another user or a channel has the name, in
	## any case (`NameTaken`), or `human` is not among its users
	## (`NoSuchHuman`), or the name breaks a new human's other rules
	## (`check_new_human_name`). The human's own name is theirs, so they may
	## keep it in another case, or one like it, and the name they leave is
	## free again.
	rename_human : Directory,
	{ human : Users.Human, name : Name } -> Try(
		{ directory : Directory, human : Users.Human },
		[NameTaken, NameReserved, NameTooClose, NoSuchHuman],
	)
	rename_human = |Directory.(directory), { human, name }| {
		renamed = directory.users.rename_human({ human, name })?
		Directory.(directory).check_new_human_name({ name, leaving: Leaving(human.id()) })?
		keys = claim_key(directory.keys.remove(human.as_user().name().key()), name.key())?
		Ok({
			directory: Directory.({ ..directory, users: renamed.users, keys }),
			human: renamed.human,
		})
	}

	## Whether `name` may be a new name for a human, beside every name but
	## the one the human `leaving` holds: refused when another user or a
	## channel has it in any case (`NameTaken`); when it looks like a
	## reserved word or holds an admin word (`NameSkeleton.is_reserved_name`,
	## `NameReserved`); or when it
	## looks like another user's name or a channel's (their `NameSkeleton`s
	## are equal, `NameTooClose`). Only a name being chosen is checked: the
	## names the directory holds already are never judged.
	check_new_human_name : Directory,
	{ name : Name, leaving : [NoOne, Leaving(UserId)] } -> Try(
		{},
		[NameTaken, NameReserved, NameTooClose],
	)
	check_new_human_name = |Directory.(directory), { name, leaving }| {
		others = directory.users.to_list().drop_if(
			|user|
				match leaving {
					NoOne => Bool.False
					Leaving(id) => user.id() == id
				},
		)
		held_channels = directory.channels.to_list()
		key = name.key()
		skeleton = NameSkeleton.of_name(name)
		is_taken =
			others.any(|user| user.name().key() == key)
				or held_channels.any(|channel| channel.name().key() == key)
		if is_taken {
			Err(NameTaken)
		} else if NameSkeleton.is_reserved_name(name) {
			Err(NameReserved)
		} else if
			others.any(|user| NameSkeleton.of_name(user.name()) == skeleton)
				or held_channels.any(|channel| NameSkeleton.of_channel(channel.name()) == skeleton)
				{
					Err(NameTooClose)
				} else {
			Ok({})
		}
	}

	## The humans whose names look like `name`: their `NameSkeleton` is its
	## skeleton, as it is whenever their name is `name` in any case.
	humans_alike_list : Directory, Name -> List(Users.Human)
	humans_alike_list = |Directory.(directory), name| {
		skeleton = NameSkeleton.of_name(name)
		directory.users.to_list()
			.keep_if(|user| NameSkeleton.of_name(user.name()) == skeleton)
			.keep_oks(|user| user.as_human())
	}

	## The directory without the humans `released`, whose names are free
	## again, and every channel that held one of them, without them, for the
	## caller to write. Only an invited human who never joined is released
	## (`LapsedInvitee`); the caller decides that. Refused as `from_stored`
	## refuses what it would leave: the founder released (`NoFounder`), or
	## an agent's owner without the agent (`BadOwner`, naming the agent);
	## and, through `check_whole`, a channel left naming a member who is no
	## user (`UnknownMember`), which taking them out of every channel first
	## rules out. Releasing makes ids
	## disappear from the directory, which nothing did before: a channel's
	## members written from a directory read before a release would name a
	## member who is no user, and the chat would refuse to read its
	## directory. So any future point that lets the turn go between reading
	## the directory and writing members needs review.
	release_humans : Directory,
	List(Users.Human) -> Try(
		{ directory : Directory, changed : List(Channels.Channel) },
		[NoFounder, BadOwner(UserId), UnknownMember(ChannelName)],
	)
	release_humans = |Directory.(directory), released| {
		ids = released.map(|human| human.id())
		remaining = directory.users.remaining_without(ids)?
		left = directory.channels.members_removed(ids)
		keys = released.fold(
			directory.keys,
			|held, human| held.remove(human.as_user().name().key()),
		)
		kept = check_whole({ users: remaining, channels: left.channels, keys })?
		Ok({ directory: kept, changed: left.changed })
	}

	## The directory with an empty channel named `name`, created by an
	## admin, and that channel.
	create_channel : Directory,
	{
		by : Admin,
		name : ChannelName,
	} -> Try(Directory.Created, [NameTaken])
	create_channel = |Directory.(directory), { by, name }| {
		keys = claim_key(directory.keys, name.key())?
		grown = directory.channels.create({ by, name })
		Ok({
			directory: Directory.({ ..directory, channels: grown.channels, keys }),
			channel: grown.channel,
		})
	}

	## The directory with a member added to a channel, as
	## `Channels.add_member` adds them; unless the member is none of its
	## users, as `from_stored` refuses them (`UnknownMember`, naming the
	## channel, through `check_whole`).
	add_member : Directory,
	Channels.MemberChange -> Try(
		Directory,
		[NoSuchChannel, AlreadyMember, UnknownMember(ChannelName)],
	)
	add_member = |Directory.(directory), change| {
		changed = directory.channels.add_member(change)?
		check_whole({ ..directory, channels: changed })
	}

	## The directory with a member removed from a channel, as
	## `Channels.remove_member` removes them.
	remove_member : Directory, Channels.MemberChange -> Try(Directory, [NoSuchChannel, NotMember])
	remove_member = |Directory.(directory), change| {
		changed = directory.channels.remove_member(change)?
		Ok(Directory.({ ..directory, channels: changed }))
	}

	## The place a channel's name or a DM's pair names, if the directory
	## holds it: a channel it holds (else `NoSuchChannel`), or a DM whose
	## every member is a human it holds (else `NoSuchHuman`), since an agent
	## can't be in a DM.
	place : Directory,
	[Channel(ChannelName), Dm(UserPair)] -> Try(
		Place,
		[NoSuchChannel, NoSuchHuman],
	)
	place = |Directory.(directory), named|
		match named {
			Channel(name) => {
				channel = directory.channels.channel(name)?
				Ok(Place.channel(channel))
			}
			Dm(pair) => {
				humans = pair.members().map_try(
					|id|
						match directory.users.user(id) {
							Ok(user) => user.as_human().map_err(|_| NoSuchHuman)
							Err(NoSuchUser) => Err(NoSuchHuman)
						},
				)?
				match humans {
					[alone] => Ok(Place.dm(Dm.between({ one: alone, other: alone })))
					[first, second] => Ok(Place.dm(Dm.between({ one: first, other: second })))
					_ => crash "Directory.place: a pair has one member or two"
				}
			}
		}

	## The directory of `users` and `channels`, as their files hold them;
	## unless two of their names are the same name (`NameTaken`), or a
	## channel has a member no user is (`UnknownMember`, naming it).
	from_stored : { users : Users, channels : Channels } -> Try(
		Directory,
		[NameTaken, UnknownMember(ChannelName)],
	)
	from_stored = |{ users: stored_users, channels: stored_channels }| {
		all_keys =
			List.concat(
				stored_users.to_list()
					.map(|user| user.name().key()),
				stored_channels.to_list().map(|channel| channel.name().key()),
			)
		keys = Set.from_list(all_keys)
		if keys.len() != all_keys.len() {
			Err(NameTaken)
		} else {
			check_whole({ users: stored_users, channels: stored_channels, keys })
		}
	}

	## The chat's owner: the first human, id 1, and its admin. This is the one
	## way to find them, so their name is read, never written in.
	chat_owner : Directory -> Users.Human
	chat_owner = |Directory.(directory)| {
		found =
			directory.users.user(UserId.chat_owner)
				?? crash "Directory.chat_owner: every directory holds its owner, id 1"
		found.as_human() ?? crash "Directory.chat_owner: id 1 is a human"
	}

	users : Directory -> Users
	users = |Directory.(directory)| directory.users

	channels : Directory -> Channels
	channels = |Directory.(directory)| directory.channels

	is_eq : _
}

## The directory `held` makes, unless a channel has a member who is none
## of its users (`UnknownMember`, naming the first such channel).
## `from_stored` ends here, and so does every way that adds a member or
## takes a user away, so none builds a directory it would refuse.
check_whole : {
	users : Users,
	channels : Channels,
	keys : Set(Name.Key),
} -> Try(Directory, [UnknownMember(ChannelName)])
check_whole = |held| {
	ids = Set.from_list(held.users.to_list().map(|user| user.id()))
	is_stray = |channel| !channel.members().all(|id| ids.contains(id))
	match held.channels.to_list().find_first(is_stray) {
		Ok(stray) => Err(UnknownMember(stray.name()))
		Err(NotFound) => Ok(Directory.(held))
	}
}

## The directory holding `grown`'s users, and the user who joined them;
## unless that user's name is already taken.
admit_new_user : Directory, Users.Addition -> Try(Directory.Addition, [NameTaken])
admit_new_user = |Directory.(directory), grown| {
	keys = claim_key(directory.keys, grown.user.name().key())?
	Ok({ directory: Directory.({ ..directory, users: grown.users, keys }), user: grown.user })
}

## The taken names' keys with `key` added; unless it is already there.
claim_key : Set(Name.Key), Name.Key -> Try(Set(Name.Key), [NameTaken])
claim_key = |keys, key|
	if keys.contains(key) {
		Err(NameTaken)
	} else {
		Ok(keys.insert(key))
	}

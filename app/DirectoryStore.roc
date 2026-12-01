## This module keeps the chat's directory, its users and channels, in the
## data folder, through `DirectoryFiles` and `AccountFiles`. It prepares the folder when the server
## starts, writing the first start's directory (`FirstStart`) into an empty
## one, and reads the directory back on each request, from memory while
## its files are unchanged (`DirectoryCache`), refusing a folder that holds
## only part of one. It is the module to swap, with
## those two, for a chat kept somewhere other than files.
import pf.Http
import AccountFiles
import ChannelName
import Channels
import Directory
import DirectoryCache
import DirectoryFiles
import FileFacts
import FirstStart
import HttpAnswer
import PageKit
import UserId
import Users

DirectoryStore :: [].{

	## Whether the server may start on its data folder: `Ready` when the folder
	## holds a whole chat, or held none and now holds the first
	## (`FirstStart`), and the directory's folders can be watched for changes
	## (`DirectoryCache`); else `Failed`.
	prepare_directory! : {} => [Failed, Ready]
	prepare_directory! = |{}|
		match prepare_files!({}) {
			Ready =>
				match DirectoryFiles.watch_directory_files!({}) {
					Ok({}) => Ready
					Err(_) => Failed
				}
			Failed => Failed
		}

	## The directory as the data folder holds it now, kept for the requests
	## after once it reads as a whole one (`DirectoryCache`); or why not.
	load_directory! : {} => Try(
		Directory,
		[
			FileSystem(FileFacts.Fault),
			StoredDirectory(Str),
			Unwatched,
			TooLarge,
		],
	)
	load_directory! = |{}| {
		read = DirectoryCache.read_directory_files!({})
		match read {
			Ok(Fresh(files)) => directory_from_files(files)
			Ok(Unkept(reading)) => {
				directory = directory_from_files(reading.contents)?
				DirectoryCache.keep!(reading) ? |TooLarge| TooLarge
				Ok(directory)
			}
			Err(Unwatched) => Err(Unwatched)
			Err(Missing) => Err(FileSystem(Missing))
			Err(Damaged) => Err(FileSystem(Damaged))
			Err(NotUtf8) => Err(FileSystem(NotUtf8))
			Err(PathRefused) => Err(FileSystem(PathRefused))
			Err(Failed) => Err(FileSystem(Failed))
		}
	}

	## The 500 for a directory that can't be read: a file's fault, files that
	## are no whole directory, a folder of theirs that can't be watched for
	## changes, or more than the server keeps in memory.
	directory_refusal : [
		FileSystem(FileFacts.Fault),
		StoredDirectory(Str),
		Unwatched,
		TooLarge,
	] -> Http.Response
	directory_refusal = |why| {
		said =
			match why {
				FileSystem(fault) => FileFacts.fault_words(fault)
				StoredDirectory(words) => "The chat's directory on disk is not whole: ${words}."
				Unwatched => "The server could not watch the chat's directory for changes, so it can't tell whether what it holds is current; its log says why."
				TooLarge => "The chat's directory is larger than the server keeps in memory."
			}
		HttpAnswer.page(500, PageKit.notice({ title: "Failed", text: said }))
	}
}

## Whether the data folder holds a whole chat, or held none and now holds
## the first.
prepare_files! : {} => [Failed, Ready]
prepare_files! = |{}|
	match DirectoryFiles.read_directory_files!({}) {
		Err(_) => Failed
		Ok(files) =>
			match files.counter {
				File(_) =>
					match directory_from_files(files) {
						Ok(_) => Ready
						Err(_) => Failed
					}
				NoFile if files.accounts.is_empty() and files.channels.is_empty() =>
					match write_first_directory!({}) {
						Ok({}) => Ready
						Err(_) => Failed
					}
				NoFile => Failed
			}
	}

## The first directory written: the founder's account, `general`'s members,
## then the counter of ids, which says the chat exists, last.
write_first_directory! : {} => Try({}, _)
write_first_directory! = |{}| {
	AccountFiles.create_account!(FirstStart.first_directory.chat_owner().as_user())?
	for channel in FirstStart.first_directory.channels().to_list() {
		DirectoryFiles.replace_channel_members!(channel)?
	}
	AccountFiles.replace_user_counter!(FirstStart.first_directory.users())?
	Ok({})
}

## The directory the files hold; or why not, in words.
directory_from_files : DirectoryFiles.Contents -> Try(Directory, [StoredDirectory(Str)])
directory_from_files = |files| {
	counter =
		match files.counter {
			File(bytes) => Ok(bytes)
			NoFile => Err(StoredDirectory("there is no counter of user ids"))
		}?
	users = Users.from_stored({
		counter,
		accounts: files.accounts,
	}) ? |why| StoredDirectory(users_words(why))
	channels =
		match Channels.from_stored(files.channels) {
			Ok(stored) => Ok(stored)
			Err(BadMembers(name)) =>
				Err(StoredDirectory("the members of #${name.to_str()} are not one id a line"))
		}?
	directory = Directory.from_stored({
		users,
		channels,
	}) ? |why| StoredDirectory(directory_words(why))
	Ok(directory)
}

users_words : [
	BadCounter,
	BadName(UserId),
	BadOwner(UserId),
	NoFounder,
	IdTaken(UserId),
	CounterBehind,
] -> Str
users_words = |why|
	match why {
		BadCounter => "the counter of user ids is not one"
		BadName(id) => "user ${id.to_str()}'s name is not a name"
		BadOwner(id) => "user ${id.to_str()}'s owner is no human"
		NoFounder => "there is no founder, a human of id 1"
		IdTaken(id) => "two users have the id ${id.to_str()}"
		CounterBehind => "the counter of user ids is behind a user's id"
	}

directory_words : [NameTaken, UnknownMember(ChannelName)] -> Str
directory_words = |why|
	match why {
		NameTaken => "two names are the same name"
		UnknownMember(name) => "#${name.to_str()} has a member who is no user"
	}

# ── tests
## The directory files of the first start, as the disk holds them.
first_files : DirectoryFiles.Contents
first_files = {
	founder = FirstStart.first_directory.chat_owner().as_user()
	{
		counter: File(FirstStart.first_directory.users().counter_bytes()),
		accounts: [Users.account_facts(founder)],
		channels: FirstStart.first_directory.channels().to_list().map(
			|channel| { name: channel.name(), members: channel.members_bytes() },
		),
	}
}

# The first start's files read back are the first directory; with no
# counter, or a counter that is no number, the files are no chat's.
## The first start's files read back are the first directory.
expect directory_from_files(first_files) == Ok(FirstStart.first_directory)

## Files with no counter are no chat's, said in words.
expect directory_from_files({
	..first_files,
	counter: NoFile,
}) == Err(StoredDirectory("there is no counter of user ids"))

## A counter that is no number is refused in words.
expect directory_from_files({
	..first_files,
	counter: File("x".to_utf8()),
}) == Err(StoredDirectory("the counter of user ids is not one"))

## A channel's member who is no user is refused in words.
expect
	directory_from_files({
		..first_files,
		channels: [
			{
				name: ChannelName.from_str("general") ?? crash "DirectoryStore's tests: a name",
				members: "1\n2\n".to_utf8(),
			},
		],
	})
		== Err(StoredDirectory("#general has a member who is no user"))

## A channel named as a user is refused in words.
expect
	directory_from_files({
		..first_files,
		channels: [
			{
				name: ChannelName.from_str("steve") ?? crash "DirectoryStore's tests: a name",
				members: "1\n".to_utf8(),
			},
		],
	})
		== Err(StoredDirectory("two names are the same name"))

import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server_settings.dart';

part 'hoster_commands.dart';
part 'settings_commands.dart';
part 'torrent_commands.dart';

/// Something a client is asked to do.
sealed class ClientCommand {
  /// Creates the command.
  const new();
}

/// A command for chosen items.
///
/// The list is never empty: a client must not fall back to "every item", as
/// Transmission does for a request without ids.
sealed class ItemsCommand extends ClientCommand {
  /// Creates the command.
  ///
  /// [ids] the items, at least one.
  new(this.ids) : assert(ids.isNotEmpty, 'At least one item');

  /// The items.
  final List<ItemId> ids;
}

/// Starts items.
final class StartItems extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the items.
  /// [force] whether to start them ahead of the queue.
  new(super.ids, {this.force = false});

  /// Whether to start the items ahead of the queue.
  final bool force;
}

/// Stops items.
final class StopItems extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the items.
  new(super.ids);
}

/// Removes items from the list.
final class RemoveItems extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the items.
  /// [deleteData] whether to delete their downloaded data too.
  new(super.ids, {required this.deleteData});

  /// Whether to delete the downloaded data too.
  final bool deleteData;
}

/// Checks the data of items already on disk.
final class VerifyItems extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the items.
  new(super.ids);
}

/// Where to move items in the queue.
enum QueueMove {
  /// To the top.
  top,

  /// One place up.
  up,

  /// One place down.
  down,

  /// To the bottom.
  bottom,
}

/// Moves items within the queue.
final class MoveInQueue extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the items.
  /// [move] where to move them.
  new(super.ids, this.move);

  /// Where to move the items.
  final QueueMove move;
}

/// Replaces the labels of items.
final class SetLabels extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the items.
  /// [labels] the labels each item gets.
  new(super.ids, this.labels);

  /// The labels each item gets.
  final Set<String> labels;
}

/// Changes the folder of items.
final class SetLocation extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the items.
  /// [path] the new folder, as the server sees it.
  /// [moveData] whether the server moves the data or only looks there.
  new(super.ids, this.path, {required this.moveData});

  /// The new folder, as the server sees it.
  final String path;

  /// Whether the server moves the data or only looks for it there.
  final bool moveData;
}

/// Renames an item.
final class RenameItem extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the item.
  /// [name] the new name.
  const new(this.id, this.name);

  /// The item.
  final ItemId id;

  /// The new name.
  final String name;
}

/// Limits the server's overall speed.
final class SetGlobalSpeedLimits extends ClientCommand {
  /// Creates the command.
  ///
  /// [downloadBytesPerSecond] the download limit, or null for none.
  /// [uploadBytesPerSecond] the upload limit, or null for none.
  const new({this.downloadBytesPerSecond, this.uploadBytesPerSecond});

  /// The download limit, or null for none.
  final int? downloadBytesPerSecond;

  /// The upload limit, or null for none.
  final int? uploadBytesPerSecond;
}

/// Switches the server's alternative, slower speed limits on or off.
final class SetAlternativeSpeed extends ClientCommand {
  /// Creates the command.
  ///
  /// [enabled] whether the alternative limits apply.
  const new({required this.enabled});

  /// Whether the alternative limits apply.
  final bool enabled;
}

part of 'command.dart';

/// Changes options of a Transmission daemon.
final class SetDaemonOptions extends ClientCommand {
  /// Creates the command.
  ///
  /// [options] the options that change; the others stay.
  const new(this.options);

  /// The options that change.
  final DaemonOptions options;
}

/// Downloads the blocklist again from its address.
final class UpdateBlocklist extends ClientCommand {
  /// Creates the command.
  const new();
}

/// Changes options of a JDownloader.
final class SetJDownloaderOptions extends ClientCommand {
  /// Creates the command.
  ///
  /// [options] the options that change; the others stay.
  const new(this.options);

  /// The options that change.
  final JDownloaderOptions options;
}

/// Adds an account at a file host.
final class AddPremiumAccount extends ClientCommand {
  /// Creates the command.
  ///
  /// [host] the file host.
  /// [username] the login name.
  /// [password] the password, which the server keeps and never returns.
  const new({
    required this.host,
    required this.username,
    required this.password,
  });

  /// The file host.
  final String host;

  /// The login name.
  final String username;

  /// The password.
  final String password;
}

/// A command for chosen premium accounts.
sealed class AccountsCommand extends ClientCommand {
  /// Creates the command.
  ///
  /// [ids] the accounts, at least one.
  new(this.ids) : assert(ids.isNotEmpty, 'At least one account');

  /// The accounts.
  final List<String> ids;
}

/// Switches the use of premium accounts on or off.
final class SetAccountsEnabled extends AccountsCommand {
  /// Creates the command.
  ///
  /// [ids] the accounts.
  /// [enabled] whether they are used.
  new(super.ids, {required this.enabled});

  /// Whether the accounts are used.
  final bool enabled;
}

/// Asks the file hosts about premium accounts again.
final class RefreshAccounts extends AccountsCommand {
  /// Creates the command.
  ///
  /// [ids] the accounts.
  new(super.ids);
}

/// Removes premium accounts.
final class RemoveAccounts extends AccountsCommand {
  /// Creates the command.
  ///
  /// [ids] the accounts.
  new(super.ids);
}

/// Replaces the login of a premium account.
final class ChangeAccountLogin extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the account.
  /// [username] the new login name.
  /// [password] the new password.
  const new(this.id, {required this.username, required this.password});

  /// The account.
  final String id;

  /// The new login name.
  final String username;

  /// The new password.
  final String password;
}

/// Reconnects the internet connection now for a new address.
final class ReconnectNow extends ClientCommand {
  /// Creates the command.
  const new();
}

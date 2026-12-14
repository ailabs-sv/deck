import 'package:deck_protocol/deck_protocol.dart';

/// A coding agent on this Mac, signed in to one account.
typedef Agent = ({String id, String name});

/// How much of each agent's allowance is left.
abstract interface class AgentUsage {
  /// The agents installed here. Only looks at which files exist.
  Future<List<Agent>> find();

  /// Asks the agent's own command line tool, which keeps its sign-in to itself.
  /// Null when it does not say. Throws when it can't be asked.
  Future<DeckReading?> read(String agentId);
}

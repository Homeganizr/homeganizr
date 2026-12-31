/// The messages of the live connection that only say "this changed". A query names the ones that make it read again.
enum LiveEvent {
  /// A place was added, renamed, moved, put in another order or deleted. Its items and its tasks change with it: a list
  /// that shows either names this event too.
  places,
  items,
  tasks,
  members,
  invites,

  /// The household's time zone changed. An event for the tasks follows it.
  household,
  agentSettings,

  /// The member's agent tokens or connected assistants.
  agentTokens,

  devices,

  /// The member asked for a change of their email, cancelled it, or their email changed.
  emailChange,

  /// The member's own record changed. The message brings the record to the session; this is for what stands beside it.
  me,
}

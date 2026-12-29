import '../api/gen/homeganizr_api.dart';
import '../l10n/gen/app_localizations.dart';

/// The plain name of every tool that an agent can have, in the language of [texts]. A tool added to the contract has to
/// be added here: `tool_labels_test.dart` fails until it is.
Map<String, String> toolLabels(AppLocalizations texts) => {
  'complete_occurrence': texts.agentsToolsCompleteOccurrence,
  'create_task': texts.agentsToolsCreateTask,
  'delete_task': texts.agentsToolsDeleteTask,
  'discard_occurrence': texts.agentsToolsDiscardOccurrence,
  'get_me': texts.agentsToolsGetMe,
  'get_now': texts.agentsToolsGetNow,
  'get_task': texts.agentsToolsGetTask,
  'get_upcoming': texts.agentsToolsGetUpcoming,
  'list_members': texts.agentsToolsListMembers,
  'list_tasks': texts.agentsToolsListTasks,
  'create_place': texts.agentsToolsCreatePlace,
  'delete_place': texts.agentsToolsDeletePlace,
  'list_places': texts.agentsToolsListPlaces,
  'move_place': texts.agentsToolsMovePlace,
  'rename_place': texts.agentsToolsRenamePlace,
  'reorder_places': texts.agentsToolsReorderPlaces,
  'list_items': texts.agentsToolsListItems,
  'get_item': texts.agentsToolsGetItem,
  'create_item': texts.agentsToolsCreateItem,
  'update_item': texts.agentsToolsUpdateItem,
  'move_item': texts.agentsToolsMoveItem,
  'delete_item': texts.agentsToolsDeleteItem,
  'change_item_quantity': texts.agentsToolsChangeItemQuantity,
  'search_things': texts.agentsToolsSearchThings,
  'list_expiring_items': texts.agentsToolsListExpiringItems,
  'list_low_items': texts.agentsToolsListLowItems,
  'set_place_picture': texts.agentsToolsSetPlacePicture,
  'remove_place_picture': texts.agentsToolsRemovePlacePicture,
  'set_item_picture': texts.agentsToolsSetItemPicture,
  'remove_item_picture': texts.agentsToolsRemoveItemPicture,
  'pause_task': texts.agentsToolsPauseTask,
  'preview_schedule': texts.agentsToolsPreviewSchedule,
  'resume_task': texts.agentsToolsResumeTask,
  'set_step_ticked': texts.agentsToolsSetStepTicked,
  'undo_occurrence': texts.agentsToolsUndoOccurrence,
  'update_me': texts.agentsToolsUpdateMe,
  'update_my_profile': texts.agentsToolsUpdateMyProfile,
  'update_task': texts.agentsToolsUpdateTask,
};

/// The plain name of the tool [name]. A tool that the server knows and this build does not is shown by its technical
/// name, rather than not at all.
String toolLabel(AppLocalizations texts, String name) => toolLabels(texts)[name] ?? name;

/// The tools in their groups, in the order of the screen. A group without a tool is left out, and so is a tool of a group
/// that this build does not know.
List<({String id, String name, List<AgentTool> tools})> toolGroups(AppLocalizations texts, List<AgentTool> tools) => [
  for (final (group, name) in [
    (AgentToolGroup.reading, texts.agentsGroupsReading),
    (AgentToolGroup.tasks, texts.agentsGroupsTasks),
    (AgentToolGroup.things, texts.agentsGroupsThings),
    (AgentToolGroup.you, texts.agentsGroupsYou),
  ])
    if (tools.where((tool) => tool.group == group).toList() case final inGroup when inGroup.isNotEmpty)
      (id: group.toJson(), name: name, tools: inGroup),
];

/// The signed-in member and the household as the server writes them.
library;

Map<String, Object?> me({
  String name = 'Sam',
  int version = 1,
  bool owner = true,
  String language = 'en',
  String timeFormat = 'h12',
  String? chosenTimeFormat,
  String timeZone = 'Europe/Paris',
}) => {
  'version': version,
  'member': {
    'id': 'sam',
    'name': name,
    'email': 'sam@example.test',
    'colour': 'yellow',
    'language': language,
    'time_format': timeFormat,
    'chosen_time_format': ?chosenTimeFormat,
    'owner': owner,
  },
  'household': {'id': 'home', 'time_zone': timeZone},
};

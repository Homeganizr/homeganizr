import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void _nothing() {}

/// Every widget with the words of a talkative French household. French is about a third longer than English.
Widget _french(TextEditingController password) {
  const title = 'Sortir les encombrants sur le trottoir avant le passage du camion de la mairie';
  const sentence =
      'Tous les deux mois, le premier mercredi ouvrable du mois, à partir du mercredi 2 décembre et '
      'jusqu’à la fin de l’année prochaine.';
  const word = 'Anticonstitutionnellement';
  final chips = [
    const ArcadeChip.person('Marie-Clémentine de la Rochefoucauld', color: MemberColor.lime),
    const ArcadeChip.place('Buanderie du sous-sol, à côté de la chaudière'),
    const ArcadeChip.none('Personne en particulier'),
  ];
  UndoRow undo(String id) => UndoRow(
    id: id,
    text: 'Tâche terminée, merci à toute la maisonnée',
    leaves: 'Quitte la liste dans quelques secondes',
    next: 'La prochaine aura lieu le mercredi 3 février 2027.',
    undoLabel: 'Annuler tout de suite',
    onUndo: _nothing,
    frozenAt: 0.5,
  );
  TaskCard card(String id, TaskCardStatus status, {bool compact = false, bool plain = false}) => TaskCard(
    id: id,
    title: title,
    checkLabel: 'Fait : $title',
    time: const TimePlate('À partir de 20 h 30'),
    meta: sentence,
    chips: chips,
    status: status,
    compact: compact,
    plain: plain,
    onOpen: _nothing,
    onCheckedChange: (_) {},
    discardLabel: 'Laisser tomber cette fois-ci',
    onDiscard: _nothing,
    undo: undo(id),
  );
  const options = [
    SegmentedOption('a', 'Toute la maisonnée'),
    SegmentedOption('b', word),
    SegmentedOption('c', 'Personne en particulier'),
  ];
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 24,
    children: [
      const Logo(),
      for (final look in HeadingLook.values) Heading('Tâches ménagères de la semaine prochaine', look: look),
      const SmallLabel('Encore à faire depuis les jours précédents, sans urgence'),
      const SectionHeader(
        'Toujours en attente depuis longtemps',
        note: 'Depuis les jours précédents, sans aucune urgence',
      ),
      const ExplainedHeader('Rangements et emplacements', text: sentence),
      const PageHead('Aujourd’hui', eyebrow: 'Mercredi 23 septembre deux mille vingt-six', sub: sentence),
      for (final size in ButtonSize.values)
        for (final variant in ButtonVariant.values)
          ArcadeButton(
            id: '${size.name}.${variant.name}',
            label: 'Ajouter une nouvelle tâche ménagère',
            size: size,
            variant: variant,
            plus: variant == ButtonVariant.primary,
            icon: variant == ButtonVariant.quiet ? ArcadeIcons.search : null,
            onPressed: _nothing,
          ),
      Row(
        children: [
          for (final (id, label) in const [
            ('now', 'Maintenant'),
            ('upcoming', 'Prochainement'),
            ('tasks', 'Toutes les tâches'),
          ])
            Expanded(
              child: NavKey(id: id, icon: ArcadeIcons.now, label: label, url: '/', onPressed: _nothing),
            ),
        ],
      ),
      const NavKey(
        id: 'rail',
        icon: ArcadeIcons.house,
        label: 'Les membres de la maison',
        url: '/',
        look: NavKeyLook.rail,
        onPressed: _nothing,
      ),
      ArcadeToggle(id: 'toggle', label: sentence, value: true, onChanged: (_) {}),
      SegmentedControl(
        id: 'one',
        legend: 'Qui s’en occupera la prochaine fois ?',
        options: options,
        value: 'a',
        onChanged: (_) {},
      ),
      SegmentedControl(
        id: 'colours',
        legend: 'Couleur de la personne',
        options: [
          for (final color in MemberColor.values)
            SegmentedOption(color.name, 'Citron vert très lumineux', mark: color, disabled: color == MemberColor.sky),
        ],
        value: 'lime',
        onChanged: (_) {},
      ),
      const Align(
        alignment: Alignment.centerLeft,
        child: MemberKey(
          'Marie-Clémentine de la Rochefoucauld',
          id: 'me',
          color: MemberColor.lime,
          label: 'Moi',
          url: '/me',
          onPressed: _nothing,
        ),
      ),
      SegmentedControl(
        id: 'fill',
        legend: 'Quand ?',
        look: SegmentedLook.fill,
        options: const [
          SegmentedOption('a', 'Un jour précis'),
          SegmentedOption('b', 'Avant un jour'),
          SegmentedOption('c', 'Sans date'),
        ],
        value: 'b',
        onChanged: (_) {},
      ),
      SegmentedControl(
        id: 'examples',
        legend: 'Affichage de l’heure',
        options: const [
          SegmentedOption('a', 'Sur douze heures', example: '8:30 de l’après-midi'),
          SegmentedOption('b', 'Sur vingt-quatre heures', example: '20 h 30'),
        ],
        value: 'a',
        onChanged: (_) {},
      ),
      OptionCards(
        id: 'cards',
        legend: 'Répétition de la tâche',
        options: const [
          OptionCard('a', title: 'Selon le calendrier de la maison', text: sentence),
          OptionCard('b', title: 'Après la dernière fois', text: 'Sept jours après que quelqu’un l’a terminée.'),
        ],
        value: 'a',
        onChanged: (_) {},
      ),
      const ArcadeTextInput(
        id: 'title',
        label: 'Nom de la tâche tel qu’il apparaîtra dans les listes',
        hint: sentence,
        error: 'Un nom est nécessaire pour retrouver cette tâche plus tard.',
        placeholder: 'Qu’est-ce qui doit être fait dans la maison ?',
      ),
      ArcadeSelect(
        id: 'room',
        label: 'Pièce où se passe la tâche, si elle en a une',
        options: const [SelectOption('Buanderie du sous-sol, à côté de la chaudière')],
        value: 'Buanderie du sous-sol, à côté de la chaudière',
        onChanged: (_) {},
      ),
      ArcadeNumberField(
        id: 'every',
        label: 'Tous les combien de temps cette tâche revient-elle ?',
        value: '999',
        error: 'Un nombre entier de 1 à 999 est nécessaire.',
        unit: ArcadeSelect(
          id: 'unit',
          label: 'Unité',
          options: const [SelectOption('semaines complètes')],
          value: 'semaines complètes',
          onChanged: (_) {},
        ),
        onChanged: (_) {},
      ),
      ArcadeNumberField(
        id: 'left',
        label: 'Quantité',
        value: '12',
        unitText: 'jours après la dernière fois',
        onChanged: (_) {},
      ),
      ArcadeDateField(
        id: 'date',
        label: 'Date de péremption indiquée sur l’emballage',
        words: frenchDate,
        value: '2026-12-30',
        hint: sentence,
        error: 'Cette date n’existe pas dans le calendrier.',
        onChanged: (_) {},
      ),
      DateCalendar(id: 'date', words: frenchDate, value: '2026-12-30', today: '2026-12-02', onChosen: (_) {}),
      ArcadeTimeField(
        id: 'time',
        label: 'Heure à partir de laquelle la faire',
        words: frenchTime,
        value: '22:30',
        onChanged: (_) {},
      ),
      FormKeys(
        main: ArcadeButton(id: 'save', label: 'Enregistrer les changements', size: ButtonSize.lg, onPressed: _nothing),
        others: [ArcadeButton(id: 'cancel', label: 'Annuler', size: ButtonSize.lg, onPressed: _nothing)],
      ),
      for (final chip in chips) Row(children: [Flexible(child: chip)]),
      card('open', TaskCardStatus.open),
      card('compact', TaskCardStatus.open, compact: true),
      card('plain', TaskCardStatus.open, plain: true),
      card('done', TaskCardStatus.donePending),
      card('discarded', TaskCardStatus.discardedPending),
      for (final look in NoteLook.values)
        Note(sentence, look: look, title: 'Une nouvelle version est prête à être utilisée'),
      const Align(
        alignment: Alignment.centerLeft,
        child: TextLink('Mot de passe oublié depuis longtemps ?', id: 'link', url: '/', onPressed: _nothing),
      ),
      LanguageKeys(legend: 'Langue', value: 'fr', small: true, onChanged: (_) {}),
      PasswordField(
        label: 'Mot de passe de la maison',
        words: (show: 'Afficher', hide: 'Masquer', showName: 'Afficher le mot de passe', hideName: 'Masquer'),
        controller: password,
        hint: sentence,
      ),
      NewVersionNote(
        text: 'Une nouvelle version de l’application est prête.',
        refreshLabel: 'Actualiser la page',
        onRefresh: _nothing,
      ),
      for (final page in [false, true])
        EmptyState(
          'Rien de prévu pour aujourd’hui ni demain',
          icon: ArcadeIcons.house,
          text: sentence,
          page: page,
          action: ArcadeButton(id: 'all.$page', label: 'Voir toutes les tâches de la maison', onPressed: _nothing),
        ),
      const LoadingLine('Chargement des tâches de toute la maison en cours…', id: 'loading'),
      const SchedulePlain(
        label: 'En toutes lettres et en français',
        sentence: sentence,
        note: 'Les mois sans 31 utilisent leur dernier jour, y compris février.',
        datesLabel: 'Prochaines dates prévues',
        dates: [
          NextDate(weekday: 'mer.', date: '2 septembre 2026'),
          NextDate(weekday: 'dim.', date: '31 janvier 2027'),
        ],
        more: 'Et ainsi de suite, tous les deux mois',
      ),
      const SchedulePlain.problem(label: 'En toutes lettres', message: sentence),
      Panel(
        id: 'panel',
        number: 12,
        title: 'Langue et format des dates de la maison',
        child: Builder(builder: (context) => ArcadeText(sentence, style: context.type.bodyDim)),
      ),
      ArcadeRow(
        id: 'member',
        name: 'Marie-Clémentine de la Rochefoucauld',
        leading: const MemberMark('Marie'),
        tags: const [
          Tag('Propriétaire de la maison', tint: TagTint.role),
          Tag('Invitation envoyée'),
        ],
        lines: const ['marie-clementine.de.la.rochefoucauld@example.test', sentence],
        keys: [
          ArcadeButton(id: 'again', label: 'Envoyer à nouveau', size: ButtonSize.sm, onPressed: _nothing),
          ArcadeButton(id: 'take-back', label: 'Retirer l’invitation', size: ButtonSize.sm, onPressed: _nothing),
        ],
      ),
      TimeZoneRow(
        'Les journées de la maison suivent l’heure de',
        strong: 'Saint-Pierre-et-Miquelon',
        action: ArcadeButton(id: 'zone', label: 'Changer', size: ButtonSize.sm, onPressed: _nothing),
      ),
      ArcadeDialog(
        id: 'sample',
        barLabel: 'Supprimer définitivement la tâche',
        title: 'Supprimer cette tâche ménagère ?',
        note: const NoteRegion(
          id: 'problem',
          gap: 10,
          child: Note('La maison ne répond pas pour le moment.', look: NoteLook.field),
        ),
        actions: [
          ArcadeButton(id: 'keep', label: 'La garder encore', onPressed: _nothing),
          ArcadeButton(id: 'delete', label: 'Supprimer la tâche', variant: ButtonVariant.discard, onPressed: _nothing),
        ],
        children: const [DialogText(', $sentence', strong: title)],
      ),
    ],
  );
}

void main() {
  setUpAll(loadFonts);

  for (final width in const [260.0, 320.0, 375.0, 1280.0]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('long French words have their room in $width with text x$scale', (tester) async {
        final password = TextEditingController();
        addTearDown(password.dispose);
        await pumpDesign(
          tester,
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 24, 16), child: _french(password)),
          size: Size(width, 2000),
          textScale: scale,
          scrolls: true,
        );
        expect(tester.takeException(), isNull);
        expectWordsApart(tester);
      });
    }
  }
}

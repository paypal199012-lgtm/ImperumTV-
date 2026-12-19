# Hinweise für Claude

- Antworten an den Nutzer auf Deutsch.
- Die App (www/js/app.js) gibt es auf Deutsch, Englisch und Französisch. Neue Texte, die Kunden sehen, immer so schreiben:
  `T("Deutscher Text")` bzw. mit Werten `Tf("Noch {0} Tage", [n])`, und oben in `I18N_D` den Eintrag
  `"Deutscher Text": ["English", "Français"]` ergänzen. Fehlt der Eintrag, erscheint der deutsche Text.
  Fehlerberichte an den Admin (Report.send …) bleiben deutsch, ohne T().

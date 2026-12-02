enum InsertionMode { afterFirstEpisode, afterEpisode, customTime }

extension InsertionModeLabel on InsertionMode {
  String get label => switch (this) {
        InsertionMode.afterFirstEpisode => 'After first episode',
        InsertionMode.afterEpisode => 'After selected episode',
        InsertionMode.customTime => 'Custom time',
      };
}

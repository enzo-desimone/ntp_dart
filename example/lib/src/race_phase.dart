/// The moments of a race.
enum RacePhase {
  /// Everybody is waiting for the user.
  ready,

  /// The servers have been asked, and some have not answered yet.
  onYourMarks,

  /// All the answers are here: they are shown in slow motion.
  running,

  /// The winner is on the line, and nobody moves: a photo finish.
  finished;

  bool get isBusy => this == onYourMarks || this == running;
}

const marksDuration = Duration(milliseconds: 1300);

/// How long the slow motion lasts.
///
/// With [marksDuration] it is more than 4 seconds: NIST does not want to be
/// asked more often than that.
const runDuration = Duration(milliseconds: 2800);

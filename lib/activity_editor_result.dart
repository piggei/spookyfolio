/// Result returned by an activity editing workflow.
///
/// A validated draft is not a completed backend mutation.
/// An uncertain outcome requests read-only reconciliation, not success.
enum ActivityEditorResult { created, updated, deleted, outcomeUnknown }

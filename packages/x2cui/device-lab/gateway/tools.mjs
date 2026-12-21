// Keep tool descriptions and the remote experiment list shared with the page.
export const reads = {
 lab_environment:'Read browser version, display mode, secure context and isolation.',
 lab_permissions:'Read the last permission observations and prompt answers. Never request access.',
 lab_experiments:'List checks and their latest outcomes, including any active check.',
 lab_audio:'Read recent microphone, audio session, playback and interruption events.',
 lab_timeline:'Read the last 300 UTC diagnostic events from this open page.',
 lab_report:'Read the session report without notes or previous launches. Leaves active checks running.',
 lab_status:'Current check, pending human action, control state and browser API availability. Presence does not prove operation.'
}
export const writes = {
 lab_select:'Select a check by exact title without starting it.',
 lab_configure:'Set access-only microphone and explicit audio session options.',
 lab_start:'Request one selected check. Sensitive operations require local approval.',
 lab_sequence:'Request one ordered run of distinct checks with local approval. Wait for observations.',
 lab_stop:'Stop the run and release resources.',
 lab_reset:'Request local confirmation to clear current results. Retains permissions and timeline.'
}
export const checks=['Microphone','Camera','Location','Generated sound','Audio file','Touch or mouse','QR recognition','Motion','Orientation']

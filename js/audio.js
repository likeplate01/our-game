// OWNER: Agent 2. Silent placeholder. Keep these function names, js/main.js calls them.
// Sounds: pistol smg shotgun rifle reload empty hit zombie_die zombie_groan spit explosion
//         player_hurt dash pickup wave_start wave_clear upgrade game_over
// Moods for music(): 'menu' | 'calm' | 'fight' | 'boss' | 'off'
window.AUDIO = {
  init: function () {},               // called on the first click or key press
  play: function (name, volume) {},   // volume 0 to 1, already lowered for far-away sounds
  music: function (mood) {},
  setMuted: function (muted) {}
};

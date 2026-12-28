//! Rain that sounds like what it lands on. A few random columns around the player are looked at each
//! tick; a drop on a block with a voice plays a short vanilla sound there.
mod kind;

use kind::Kind;
use mod_api::*;
use std::sync::Mutex;

const ENABLED: &str = "enabled";
const VOLUME: &str = "volume";
const DENSITY: &str = "density";
const REACH: i32 = 9;
const COLUMNS: usize = 10;
const MOST_PER_TICK: usize = 1;

#[derive(Default)]
pub struct Mod { state: Mutex<State> }

#[derive(Default)]
struct State {
    seed: u64,
    /// Ticks until each kind may be heard again, so a floor of note blocks stays a patter.
    rest: [u8; Kind::ALL.len()],
}

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
    fn unit(&mut self) -> f32 { (self.next() >> 40) as f32 / (1u64 << 24) as f32 }
    fn offset(&mut self) -> i32 { (self.next() >> 33) as i32 % (2 * REACH + 1) - REACH }
}

/// Rain rather than snow or nothing, as vanilla's biome temperature decides it (without its noise).
fn rains(host: &dyn ClientHost, level: LevelRef, pos: [i32; 3]) -> bool {
    level.client_biome(host, pos).and_then(|id| level.biome_properties(host, &id)).is_some_and(|b| {
        b.has_precipitation && b.temperature - (pos[1] - 80).max(0) as f32 * 0.00125 >= 0.15
    })
}

#[mod_api::horizon_mod]
impl Hooks for Mod {
    fn register(&self, registrar: &mut dyn Registrar, _: &RegistrationContext) {
        let label = |key: &str| format!("rain_on_blocks.setting.{key}");
        let _ = registrar.register_setting(SettingSpec::toggle(ENABLED, label(ENABLED), true));
        let _ = registrar.register_setting(SettingSpec::range(VOLUME, label(VOLUME), 0.0, 2.0, 0.1, 1.0));
        let _ = registrar.register_setting(SettingSpec::range(DENSITY, label(DENSITY), 0.1, 2.0, 0.1, 1.0));
        for kind in Kind::ALL {
            let _ = registrar.register_setting(SettingSpec::toggle(kind.key(), label(kind.key()), true));
        }
    }

    fn client_tick_post(&self, host: &mut dyn ClientHost, _: &mut ClientTickPostEvent) {
        if host.is_paused() || host.setting_bool(ENABLED) == Some(false) {
            return;
        }
        let (Some(level), Some(camera)) = (host.local_player().and_then(|p| p.entity().level(host)), host.camera()) else { return };
        let Some((rain, _)) = level.weather(host) else { return };
        if rain < 0.2 {
            return;
        }
        let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
        let mut rng = Rng(if state.seed == 0 { 0x9E37_79B9_7F4A_7C15 } else { state.seed });
        for rest in &mut state.rest {
            *rest = rest.saturating_sub(1);
        }
        let eye = camera.position.map(|v| v.floor() as i32);
        let columns: Vec<(i32, i32)> =
            (0..COLUMNS).map(|_| (eye[0] + rng.offset(), eye[2] + rng.offset())).collect();
        let volume = host.setting_f64(VOLUME).unwrap_or(1.0) as f32;
        let density = host.setting_f64(DENSITY).unwrap_or(1.0) as f32;
        let mut played = 0;
        if let Ok(heights) = host.client_surface_heights(&columns, Heightmap::MotionBlocking) {
            for (&(x, z), height) in columns.iter().zip(heights) {
                let Some(top) = height.filter(|h| (h - eye[1]).abs() <= 12) else { continue };
                // Plants and carpets don't block motion, so they sit on the free block above the ground.
                let on = [top, top - 1].into_iter().find_map(|y| {
                    let state = level.block_state(host, [x, y, z])?;
                    Kind::of(&state.block().id(host)).map(|kind| (kind, y))
                });
                let Some((kind, y)) = on else { continue };
                let (sound, loud, low, high, chance) = kind.sound();
                if state.rest[kind as usize] > 0 || rng.unit() > chance * density * rain || host.setting_bool(kind.key()) == Some(false)
                    || !rains(host, level, [x, top, z])
                {
                    continue;
                }
                let at = [f64::from(x) + 0.5, f64::from(y) + 1.0, f64::from(z) + 0.5];
                let play = SoundPlay::at(sound, SoundSource::Weather, at)
                    .with_volume(loud * volume * (0.6 + 0.4 * rng.unit()))
                    .with_pitch(low + (high - low) * rng.unit());
                let _ = host.play_local_sound(&play, 0);
                state.rest[kind as usize] = kind.rest();
                played += 1;
                if played == MOST_PER_TICK {
                    break;
                }
            }
        }
        state.seed = rng.0;
    }
}

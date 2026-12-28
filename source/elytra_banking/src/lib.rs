//! Elytra flight that rolls: the mouse banks and pitches, a bank turns you, loops and barrel
//! rolls go all the way round.
mod flight;

use flight::{Attitude, wrap};
use mod_api::*;
use std::sync::{Mutex, MutexGuard};

const ID: &str = "elytra_banking";
const ENABLED: &str = "enabled";
const ROLL: &str = "roll_sensitivity";
const PITCH: &str = "pitch_sensitivity";
const YAW_KEYS: &str = "yaw_key_speed";
const BANK: &str = "bank_turn_speed";
const SMOOTH: &str = "smooth";
const INVERT: &str = "invert_pitch";
const LEVEL: &str = "auto_level";
const TOGGLE: &str = "toggle";
/// `Entity.turn`'s unit, in degrees.
const TURN: f64 = 0.15;

#[derive(Default)]
struct State {
    flying: bool,
    roll: f64,
    /// Mouse movement still to apply, in degrees: right and down.
    mouse: [f64; 2],
    /// Left and right held.
    keys: [bool; 2],
}

#[derive(Default)]
pub struct Mod {
    state: Mutex<State>,
}

impl Mod {
    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }
}

#[mod_api::horizon_mod]
impl Hooks for Mod {
    fn register(&self, registrar: &mut dyn Registrar, _: &RegistrationContext) {
        let label = |key: &str| format!("{ID}.setting.{key}");
        for spec in [
            SettingSpec::toggle(ENABLED, label(ENABLED), true),
            SettingSpec::range(ROLL, label(ROLL), 0.1, 3.0, 0.1, 1.0),
            SettingSpec::range(PITCH, label(PITCH), 0.1, 3.0, 0.1, 1.0),
            SettingSpec::range(YAW_KEYS, label(YAW_KEYS), 0.0, 120.0, 5.0, 30.0),
            SettingSpec::range(BANK, label(BANK), 0.0, 90.0, 5.0, 30.0),
            SettingSpec::toggle(SMOOTH, label(SMOOTH), true),
            SettingSpec::toggle(INVERT, label(INVERT), false),
            SettingSpec::toggle(LEVEL, label(LEVEL), false),
        ] {
            let _ = registrar.register_setting(spec);
        }
        registrar.register_key_mapping(
            KeyRegistration::new(TOGGLE, "key.keyboard.i")
                .label(&format!("{ID}.key.{TOGGLE}"))
                .context(KeyConflictContext::InGame),
        );
    }

    fn client_tick_post(&self, host: &mut dyn ClientHost, _: &mut ClientTickPostEvent) {
        if host.consume_click(ID, TOGGLE) {
            // Auto-repeat adds clicks while the key is held: one press is one toggle.
            while host.consume_click(ID, TOGGLE) {}
            let on = host.setting_bool(ENABLED) == Some(false);
            host.set_setting(ID, ENABLED, if on { "true" } else { "false" });
            let line = if on { "Elytra banking: on" } else { "Elytra banking: off" };
            let _ = host.show_action_bar(Text::literal(line));
        }
        let flying = host.setting_bool(ENABLED) != Some(false)
            && host.local_player().is_some_and(|player| {
                host.living(player.entity()).and_then(|l| l.is_gliding(host)) == Some(true)
                    && player.entity().is_in_water(host) != Some(true)
            });
        let steering = ["key.left", "key.right"].map(|key|
            host.mapping(key).ok().flatten().is_some_and(|mapping| mapping.down));
        let mut state = self.state();
        state.keys = steering;
        if flying != state.flying {
            state.flying = flying;
            state.mouse = [0.0; 2];
        }
    }


    /// While flying, the mouse is kept for the frame's own turn.
    fn player_turn(&self, _: &dyn ClientHost, event: &mut PlayerTurnEvent) -> Flow {
        let mut state = self.state();
        if state.flying {
            state.mouse[0] += event.xo * TURN;
            state.mouse[1] += event.yo * TURN;
            event.cancelled = true;
        }
        Flow::Continue
    }

    fn render_frame_pre(&self, host: &mut dyn ClientHost, event: &mut RenderFramePreEvent) {
        let seconds = event.elapsed.as_secs_f64().min(0.1);
        let mut state = self.state();
        if !state.flying {
            // Level out after landing.
            state.roll = if state.roll.abs() < 0.05 {
                0.0
            } else {
                wrap(state.roll) * (-10.0 * seconds).exp()
            };
            return;
        }
        let Some([yaw, pitch]) = host.local_player().and_then(|p| p.entity().rotation(host)) else {
            return;
        };
        let number = |key, default| host.setting_f64(key).unwrap_or(default);
        let on = |key| host.setting_bool(key) == Some(true);
        let share = if on(SMOOTH) { 1.0 - (-18.0 * seconds).exp() } else { 1.0 };
        let [right, down] = state.mouse.map(|left| left * share);
        state.mouse[0] -= right;
        state.mouse[1] -= down;
        let down = if on(INVERT) { -down } else { down };
        let keys = f64::from(i8::from(state.keys[1]) - i8::from(state.keys[0]));

        let old = Attitude { yaw: yaw.into(), pitch: pitch.into(), roll: state.roll };
        let mut new = old.turned(
            down * number(PITCH, 1.0),
            keys * number(YAW_KEYS, 30.0) * seconds,
            right * number(ROLL, 1.0),
        );
        new.yaw += new.bank_rate(number(BANK, 30.0)) * seconds;
        if on(LEVEL) {
            new.roll *= (-1.5 * seconds).exp();
        }
        if host.set_local_rotation(new.yaw as f32, new.pitch as f32).is_ok() {
            state.roll = new.roll;
        }
    }

    fn camera_roll(&self, _: &dyn ClientHost, event: &mut CameraRollEvent) {
        event.roll += self.state().roll as f32;
    }
}

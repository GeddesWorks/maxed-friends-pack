//! The view's attitude while gliding: yaw and pitch as Minecraft has them, plus a roll.
type V = [f64; 3];

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Attitude {
    /// Degrees; 0 is south, 90 west.
    pub yaw: f64,
    /// Degrees; positive looks down.
    pub pitch: f64,
    /// Degrees; positive has the right wing down.
    pub roll: f64,
}

fn mix(a: V, x: f64, b: V, y: f64) -> V {
    [a[0] * x + b[0] * y, a[1] * x + b[1] * y, a[2] * x + b[2] * y]
}
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn cross(a: V, b: V) -> V {
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
}
/// `degrees` brought to -180..180.
pub fn wrap(degrees: f64) -> f64 {
    (degrees + 180.0).rem_euclid(360.0) - 180.0
}

impl Attitude {
    fn level_right(yaw: f64) -> V {
        let (s, c) = yaw.to_radians().sin_cos();
        [-c, 0.0, -s]
    }

    /// Turned about its own axes, in degrees: nose down, nose right, right wing down.
    pub fn turned(self, pitch: f64, yaw: f64, roll: f64) -> Self {
        let (sy, cy) = self.yaw.to_radians().sin_cos();
        let (sp, cp) = self.pitch.to_radians().sin_cos();
        let forward = [-sy * cp, -sp, cy * cp];
        let right = Self::level_right(self.yaw);
        let up = cross(right, forward);
        let (s, c) = (self.roll + roll).to_radians().sin_cos();
        let (right, up) = (mix(right, c, up, -s), mix(up, c, right, s));
        let (s, c) = pitch.to_radians().sin_cos();
        let (forward, up) = (mix(forward, c, up, -s), mix(up, c, forward, s));
        let (s, c) = yaw.to_radians().sin_cos();
        let forward = mix(forward, c, right, s);

        let pitch = -forward[1].clamp(-1.0, 1.0).asin().to_degrees();
        // Straight up or down has no heading: keep the one it had.
        let heading = if forward[0].hypot(forward[2]) < 1e-5 {
            self.yaw
        } else {
            (-forward[0]).atan2(forward[2]).to_degrees()
        };
        let level = Self::level_right(heading);
        let roll = dot(up, level).atan2(dot(up, cross(level, forward))).to_degrees();
        Self {
            // As near the old yaw as can be, so nothing sees a full turn.
            yaw: self.yaw + wrap(heading - self.yaw),
            pitch,
            roll,
        }
    }

    /// The heading a bank turns towards, in degrees a second for `strength` at a full bank.
    pub fn bank_rate(self, strength: f64) -> f64 {
        self.roll.to_radians().sin() * self.pitch.to_radians().cos() * strength
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn near(a: Attitude, yaw: f64, pitch: f64, roll: f64) {
        assert!(
            wrap(a.yaw - yaw).abs() < 1e-6 && (a.pitch - pitch).abs() < 1e-6 && wrap(a.roll - roll).abs() < 1e-6,
            "{a:?} is not {yaw} {pitch} {roll}"
        );
    }
    const LEVEL: Attitude = Attitude { yaw: 30.0, pitch: 0.0, roll: 0.0 };

    #[test]
    fn level_flight_turns_as_vanilla() {
        near(LEVEL.turned(0.0, 0.0, 0.0), 30.0, 0.0, 0.0);
        near(LEVEL.turned(10.0, 0.0, 0.0), 30.0, 10.0, 0.0);
        near(LEVEL.turned(0.0, 10.0, 0.0), 40.0, 0.0, 0.0);
        near(LEVEL.turned(0.0, 0.0, 25.0), 30.0, 0.0, 25.0);
    }
    #[test]
    fn banked_pull_up_turns_into_the_bank() {
        // Right wing down, pulling the nose up, heads right.
        near(LEVEL.turned(0.0, 0.0, 90.0).turned(-20.0, 0.0, 0.0), 50.0, 0.0, 90.0);
        assert!(LEVEL.turned(0.0, 0.0, 45.0).bank_rate(30.0) > 0.0);
    }
    #[test]
    fn a_loop_comes_back() {
        let mut a = LEVEL;
        for _ in 0..180 {
            a = a.turned(-1.0, 0.0, 0.0);
        }
        near(a, 210.0, 0.0, 180.0);
        for _ in 0..180 {
            a = a.turned(-1.0, 0.0, 0.0);
        }
        near(a, 30.0, 0.0, 0.0);
    }
    #[test]
    fn a_barrel_roll_comes_back() {
        let mut a = Attitude { yaw: -170.0, pitch: 35.0, roll: 0.0 };
        for _ in 0..36 {
            a = a.turned(0.0, 0.0, 10.0);
        }
        near(a, -170.0, 35.0, 0.0);
    }
}

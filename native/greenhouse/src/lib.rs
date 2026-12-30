use godot::prelude::*;
use std::collections::HashSet;

struct Greenhouse;
#[gdextension]
unsafe impl ExtensionLibrary for Greenhouse {}

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
struct GreenhousePlanner;

// Matches RoomSocket.SocketType and the expedition grid.
const MAIN: i32 = 0;
const BREACH: i32 = 1;
const ARCH: i32 = 3;
const CELL: f32 = 42.0;

#[derive(Clone, Copy)]
struct Socket {
    pose: Transform3D,
    kind: i32,
}
impl Socket {
    fn direction(self) -> Vector3 {
        -self.pose.basis.col_c().normalized_or_zero()
    }
    fn matches(self, other: Self) -> bool {
        (self.kind == other.kind || matches!((self.kind, other.kind), (MAIN, ARCH) | (ARCH, MAIN)))
            && self.direction().dot(other.direction()) <= -0.9
    }
    fn world(self, room: Transform3D) -> Self {
        Self {
            pose: room * self.pose,
            ..self
        }
    }
}

struct Module {
    grid: Vector2i,
    sockets: Vec<Socket>,
    unique: bool,
}
impl Module {
    fn read(spec: VarDictionary) -> Self {
        let sockets = spec
            .at("sockets")
            .to::<Array<VarDictionary>>()
            .iter_shared()
            .map(|s| Socket {
                pose: s.at("transform").to(),
                kind: s.at("type").to(),
            })
            .collect();
        Self {
            grid: spec.at("grid").to(),
            sockets,
            unique: spec.at("category").to::<i32>() == 5,
        }
    }
    fn cells(&self, pose: Transform3D) -> Vec<Vector2i> {
        let mut cells = vec![];
        for x in 0..self.grid.x {
            for z in 0..self.grid.y {
                cells.push(cell(
                    pose * Vector3::new(x as f32 * CELL, 0., z as f32 * CELL),
                ));
            }
        }
        cells
    }
}
fn cell(p: Vector3) -> Vector2i {
    Vector2i::new((p.x / CELL).round() as i32, (p.z / CELL).round() as i32)
}

// Share Godot's stream, including the draws consumed by unsuccessful placements.
struct Rng(Gd<RefCounted>);
impl Rng {
    fn unit(&mut self) -> f64 {
        self.0.call("randf", &[]).to()
    }
    fn pick(&mut self, pool: &[usize]) -> usize {
        pool[self
            .0
            .call("randi_range", vslice![0, pool.len() as i64 - 1])
            .to::<i64>() as usize]
    }
    fn order(&mut self, n: usize) -> Vec<usize> {
        let mut indices: Vec<_> = (0..n).collect();
        for i in (1..n).rev() {
            let j = self.0.call("randi_range", vslice![0, i as i64]).to::<i64>();
            indices.swap(i, j as usize);
        }
        indices
    }
}

struct Floor {
    rng: Rng,
    parent: Transform3D,
    inverse: Transform3D,
    rotations: Array<Transform3D>,
    occupied: HashSet<Vector2i>,
    sockets: Vec<Socket>,
    linked: Vec<bool>,
    links: Array<Vector2i>,
    rooms: Array<VarDictionary>,
    large: bool,
    unique: bool,
    attempts: i32,
}

impl Floor {
    fn add(
        &mut self,
        id: usize,
        spec: &Module,
        rot: usize,
        pose: Transform3D,
        cells: Vec<Vector2i>,
    ) {
        self.large |= spec.grid != Vector2i::ONE;
        self.unique |= spec.unique;
        self.occupied.extend(cells);
        self.sockets
            .extend(spec.sockets.iter().map(|s| s.world(self.parent * pose)));
        self.linked.resize(self.sockets.len(), false);
        self.rooms
            .push(&vdict! {"id" => id as i32,"rotation" => rot as i32,"transform" => pose});
    }

    fn link(&mut self, a: usize, b: usize) {
        self.linked[a] = true;
        self.linked[b] = true;
        self.links.push(Vector2i::new(a as i32, b as i32));
    }

    fn growth(&mut self, along_x: bool) -> Option<usize> {
        let mut open = vec![];
        let mut best = None;
        let mut high = f64::NEG_INFINITY;
        for (i, s) in self.sockets.iter().enumerate() {
            if self.linked[i] {
                continue;
            }
            open.push(i);
            let p = cell(self.inverse * (s.pose.origin + s.direction() * (CELL * 0.5)));
            if self.occupied.contains(&p) {
                continue;
            }
            let neighbours = [
                Vector2i::LEFT,
                Vector2i::RIGHT,
                Vector2i::UP,
                Vector2i::DOWN,
            ]
            .iter()
            .filter(|&&d| self.occupied.contains(&(p + d)))
            .count();
            let across = if along_x { p.y } else { p.x };
            let noise: f64 = self.rng.0.call("randf_range", vslice![0.0, 3.8]).to();
            let score = neighbours as f64 * 1.7 - (across.abs() - 2).max(0) as f64 * 1.2 + noise;
            if score > high {
                high = score;
                best = Some(i)
            }
        }
        best.or_else(|| (!open.is_empty()).then(|| self.rng.pick(&open)))
    }

    fn attempt(&mut self, target: usize, id: usize, spec: &Module, remaining: usize) -> bool {
        let a = self.sockets[target];
        for rot in self.rng.order(4) {
            self.attempts += 1;
            let mut pose = self.rotations.at(rot);
            for i in self.rng.order(spec.sockets.len()) {
                let room = self.parent * pose;
                let b = spec.sockets[i].world(room);
                if !a.matches(b) {
                    continue;
                }
                let delta = a.pose.origin - b.pose.origin;
                pose.origin = self.inverse * (room.origin + delta);
                let cells = spec.cells(pose);
                if cells.len() <= remaining && cells.iter().all(|c| !self.occupied.contains(c)) {
                    let peer = self.sockets.len() + i;
                    self.add(id, spec, rot, pose, cells);
                    self.link(target, peer);
                    return true;
                }
            }
        }
        false
    }

    fn shortcuts(&mut self) {
        let mut first = true;
        for i in 0..self.sockets.len() {
            if self.linked[i] {
                continue;
            }
            let a = self.sockets[i];
            for j in i + 1..self.sockets.len() {
                let b = self.sockets[j];
                if self.linked[j]
                    || a.pose.origin.distance_to(b.pose.origin) > 0.75
                    || !a.matches(b)
                {
                    continue;
                }
                let chance = if a.kind == BREACH { 0.38 } else { 0.48 };
                if !first && self.rng.unit() > chance {
                    continue;
                }
                first = false;
                self.link(i, j);
                break;
            }
        }
    }
}

#[godot_api]
impl GreenhousePlanner {
    #[func]
    fn generate(
        &self,
        specs: Array<VarDictionary>,
        standard: i32,
        target: i32,
        along_x: bool,
        parent: Transform3D,
        rotations: Array<Transform3D>,
        rng: Gd<RefCounted>,
    ) -> VarDictionary {
        let modules: Vec<_> = specs.iter_shared().map(Module::read).collect();
        let pool: Vec<_> = (1..=standard as usize).collect();
        let unique: Vec<_> = (pool.len() + 1..modules.len()).collect();
        let (large, small): (Vec<_>, Vec<_>) = pool.iter().copied().partition(|&i| {
            let g = modules[i].grid;
            g.x * g.y >= 4
        });
        let mut floor = Floor {
            rng: Rng(rng),
            parent,
            inverse: parent.affine_inverse(),
            rotations,
            occupied: HashSet::new(),
            sockets: vec![],
            linked: vec![],
            links: Array::new(),
            rooms: Array::new(),
            large: false,
            unique: false,
            attempts: 0,
        };
        let entry = Transform3D::IDENTITY;
        floor.add(0, &modules[0], 0, entry, modules[0].cells(entry));
        let mut failed = 0;
        for _ in 0..180 {
            let remaining = (target as usize).saturating_sub(floor.occupied.len());
            if remaining == 0 || failed >= 40 {
                break;
            }
            let Some(socket) = floor.growth(along_x) else {
                break;
            };
            let established = floor.rooms.len() >= 3;
            let choices = if remaining >= 4
                && !floor.unique
                && !unique.is_empty()
                && established
                && floor.rng.unit() < 0.30
            {
                &unique
            } else if remaining >= 4
                && !large.is_empty()
                && (small.is_empty() || (!floor.large && (established || floor.rng.unit() < 0.13)))
            {
                &large
            } else if !small.is_empty() {
                &small
            } else {
                &pool
            };
            if choices.is_empty() {
                break;
            }
            let id = floor.rng.pick(choices);
            failed = if floor.attempt(socket, id, &modules[id], remaining) {
                0
            } else {
                failed + 1
            };
        }
        floor.shortcuts();
        vdict! {"rooms" => &floor.rooms,"links" => &floor.links,"attempts" => floor.attempts}
    }
}

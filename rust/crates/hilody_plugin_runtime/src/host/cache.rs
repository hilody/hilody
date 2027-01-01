//! `cacheStorage`: a per-plugin string cache in RAM that outlives a call. It is
//! owned by the runtime, never written to disk, and drops old data on its own,
//! so a script must expect any entry to be gone at any time.
//!
//! The app names the space of a run (`ScriptRequest::cache_key`). Runs that
//! overlap share the live space and touch it one operation at a time.

use std::rc::Rc;
use std::sync::{Arc, Mutex};

use rquickjs::{Ctx, Function, Object};

use super::{copy_capped, HostEnv};
use crate::limits::{CACHE_MAX_ENTRIES, CACHE_QUOTA_BYTES, CACHE_TOTAL_BYTES};

/// Every space of one runtime.
#[derive(Default)]
pub struct CacheStore(Mutex<Spaces>);

#[derive(Default)]
struct Spaces {
    /// Least recently used first; an empty space is not kept.
    list: Vec<Space>,
    /// Keys plus values of every space.
    bytes: usize,
}

#[derive(Default)]
struct Space {
    name: String,
    /// Oldest write first.
    entries: Vec<(String, String)>,
    /// Keys plus values of `entries`, UTF-8 bytes.
    bytes: usize,
}

impl Space {
    fn get(&self, key: &str) -> Option<String> {
        let found = self.entries.iter().find(|(k, _)| k == key);
        found.map(|(_, v)| v.clone())
    }

    /// Stores `value`, dropping the oldest writes to make room. False (nothing
    /// changed) only when this entry alone is over the quota.
    fn set(&mut self, key: String, value: String) -> bool {
        let size = key.len() + value.len();
        if size > CACHE_QUOTA_BYTES {
            return false;
        }
        self.remove(&key);
        while self.bytes + size > CACHE_QUOTA_BYTES || self.entries.len() >= CACHE_MAX_ENTRIES {
            let (k, v) = self.entries.remove(self.entries.len() - 1);
            self.bytes -= k.len() + v.len();
        }
        self.bytes += size;
        self.entries.push((key, value));
        true
    }

    fn remove(&mut self, key: &str) {
        if let Some(at) = self.entries.iter().position(|(k, _)| k == key) {
            let (k, v) = self.entries.remove(at);
            self.bytes -= k.len() + v.len();
        }
    }

    fn clear(&mut self) {
        self.entries.clear();
        self.bytes = 0;
    }
}

impl CacheStore {
    /// Runs one operation on space `name`, which becomes the most recently
    /// used; spaces unused the longest go while the total is over its cap.
    fn with<T>(&self, name: &str, op: impl FnOnce(&mut Space) -> T) -> T {
        let mut spaces = self.0.lock().unwrap_or_else(|e| e.into_inner());
        let mut space = match spaces.list.iter().position(|s| s.name == name) {
            Some(at) => spaces.list.remove(at),
            None => Space {
                name: name.to_owned(),
                ..Space::default()
            },
        };
        spaces.bytes -= space.bytes;
        let out = op(&mut space);
        if !space.entries.is_empty() {
            spaces.bytes += space.bytes;
            spaces.list.push(space);
        }
        while spaces.bytes > CACHE_TOTAL_BYTES {
            spaces.bytes -= spaces.list.remove(0).bytes;
        }
        out
    }
}

/// The space one run works on.
#[derive(Clone)]
pub struct CacheHandle {
    store: Arc<CacheStore>,
    name: String,
}

impl CacheHandle {
    /// The space `name` of `shared`; an empty name is a space of this run only.
    pub fn open(shared: &Arc<CacheStore>, name: String) -> Self {
        let store = if name.len() > 1000 {
            Arc::default()
        } else {
            shared.clone()
        };
        Self { store, name }
    }

    fn with<T>(&self, op: impl FnOnce(&mut Space) -> T) -> T {
        self.store.with(&self.name, op)
    }
}

/// Native `cacheGet/Set/Remove/Clear`; none for a run without a cache, so the
/// prelude leaves `cacheStorage` undefined.
pub fn register<'js>(
    ctx: &Ctx<'js>,
    natives: &Object<'js>,
    env: &Rc<HostEnv>,
) -> rquickjs::Result<()> {
    let Some(cache) = &env.cache else {
        return Ok(());
    };
    let c = cache.clone();
    natives.set(
        "cacheGet",
        Function::new(ctx.clone(), move |key: String| c.with(|s| s.get(&key)))?,
    )?;
    let c = cache.clone();
    natives.set(
        "cacheSet",
        Function::new(
            ctx.clone(),
            move |key: rquickjs::String<'js>, value: rquickjs::String<'js>| {
                let key = copy_capped(key, CACHE_QUOTA_BYTES)?;
                let value = copy_capped(value, CACHE_QUOTA_BYTES)?;
                rquickjs::Result::Ok(c.with(|s| s.set(key, value)))
            },
        )?,
    )?;
    let c = cache.clone();
    natives.set(
        "cacheRemove",
        Function::new(ctx.clone(), move |key: String| c.with(|s| s.remove(&key)))?,
    )?;
    let c = cache.clone();
    natives.set(
        "cacheClear",
        Function::new(ctx.clone(), move || c.with(|s| s.clear()))?,
    )
}

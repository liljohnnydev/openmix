// Keep audio writes ordered and keep the latest value while a write is in flight.
export function createCommandQueue(invoke, onError = console.error) {
  const slots = new Map();
  let revision = 0;
  return {
    get busy() { return slots.size > 0; },
    get revision() { return revision; },
    schedule(slot, command, payload) {
      revision += 1;
      let item = slots.get(slot);
      if (!item) {
        item = { pending: {}, command };
        slots.set(slot, item);
        queueMicrotask(async () => {
          try {
            while (Object.keys(item.pending).length) {
              const next = item.pending;
              item.pending = {};
              try { await invoke(item.command, next); }
              catch (error) { onError(error); }
            }
          } finally { slots.delete(slot); }
        });
      }
      // null means "leave unchanged" in the native commands.
      for (const [key, value] of Object.entries(payload)) {
        if (value !== null && value !== undefined) item.pending[key] = value;
      }
    },
  };
}

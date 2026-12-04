"""Bound password verification work per viewer and broadcast in this process."""
from collections import OrderedDict
from threading import Lock
from time import monotonic


class LiveEntryLimit:
    def __init__(self) -> None:
        self._lock = Lock()
        self._windows: OrderedDict[tuple[int, int], tuple[float, int]] = OrderedDict()

    def allow(self, user_id: int, broadcast_id: int) -> bool:
        key = (user_id, broadcast_id)
        with self._lock:
            now = monotonic()
            start, count = self._windows.get(key, (now, 0))
            if now - start >= 60:
                start, count = now, 0
            if count >= 10:
                return False
            self._windows[key] = (start, count + 1)
            self._windows.move_to_end(key)
            if len(self._windows) > 10000:
                self._windows.popitem(last=False)
            return True

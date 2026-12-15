"""Retention boundaries for standalone Mac maintenance."""
import json

SCHEMA = "CREATE TABLE IF NOT EXISTS journal_retention(id INTEGER PRIMARY KEY CHECK(id=1),payload TEXT NOT NULL)"


def retention_state(db):
    row = db.execute('SELECT payload FROM journal_retention WHERE id=1').fetchone()
    state = json.loads(row[0]) if row else {}
    floor = state.get('pruned_through', 0)
    if type(floor) is not int or floor < 0:
        raise ValueError('invalid journal retention boundary')
    return dict(state, pruned_through=floor)

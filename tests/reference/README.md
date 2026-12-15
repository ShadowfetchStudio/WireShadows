# Compatibility fixtures only

This directory preserves the 1.2.0 Python reference implementation for offline differential tests of grouping, feeds, alerts, approvals, recovery and the localhost contract. The original installation inputs are inert text under historical. The service command is retired. The installer module is only for simulated rollback tests. Nothing in this directory is installed, launched or packaged by WireShadows.

Tests load the three shared archive modules from tools/recovery and the pinned parser from Resources/vendor via relative links. The Mac build does not depend on the fixture tree. The dependency lock here is only for running those tests.

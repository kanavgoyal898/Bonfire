from importlib.metadata import version

import bonfire


def test_package_is_installed():
    assert bonfire.__doc__
    assert version("bonfire")

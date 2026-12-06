use std/assert

use ../nupm/utils/dirs.nu
use ../nupm/utils/dirs.nu [ tmp-dir REGISTRY_FILENAME ]
use ../nupm

const DIRNAME = path self .
const TEST_REGISTRY_PATH = ([tests packages registry $REGISTRY_FILENAME] | path join)


def with-test-env [closure: closure]: nothing -> nothing {
    let home = tmp-dir nupm_test --ensure
    let cache = tmp-dir 'nupm_test/cache' --ensure
    let temp = tmp-dir 'nupm_test/temp' --ensure
    let reg = { test: $TEST_REGISTRY_PATH }

    with-env {
        NUPM_HOME: $home
        NUPM_CACHE: $cache
        NUPM_TEMP: $temp
        NUPM_REGISTRIES: $reg
    } $closure

    rm --recursive $temp
    rm --recursive $cache
    rm --recursive $home
}

# Examples:
#     make sure `$env.NUPM_HOME/scripts/script.nu` exists
#     > assert installed [scripts script.nu]
def "assert installed" [path_tokens: list<string>] {
    assert ($path_tokens | prepend $env.NUPM_HOME | path join | path exists)
}

def check-file-content [content: string] {
    let file_str = open ($env.NUPM_HOME | path join scripts spam_script.nu)
    assert ($file_str | str contains $content)
}


export def install-script [] {
    with-test-env {
        nupm install --path tests/packages/spam_script

        assert installed [scripts spam_script.nu]
        assert installed [scripts spam_bar.nu]
    }
}

export def install-module [] {
    with-test-env {
        nupm install --path tests/packages/spam_module

        assert installed [scripts script.nu]
        assert installed [modules spam_module]
        assert installed [modules spam_module mod.nu]
    }
}

export def install-custom [] {
    with-test-env {
        nupm install --path tests/packages/spam_custom

        assert installed [plugins nu_plugin_test]
    }
}


export def install-custom-git [] {
    with-test-env {
        nupm install --git https://github.com/nushell/nupm.git

        assert installed [modules nupm]
    }
}

export def install-from-local-registry [] {
    with-test-env {
        $env.NUPM_REGISTRIES = {}
        nupm install --registry $TEST_REGISTRY_PATH spam_script
        check-file-content 0.2.0
    }

    with-test-env {
        nupm install --registry test spam_script
        check-file-content 0.2.0
    }

    with-test-env {
        nupm install spam_script
        check-file-content 0.2.0
    }

    with-test-env {
        $env.NUPM_GIT_CLONE_ARGS = [
            "--reference-if-able"
            ($DIRNAME | path join ".." | path expand)
        ]

        # The registry requests main; do not override it with a detached clone.
        nupm install spam_git
        assert installed [modules spam_git]
        assert installed [scripts script.nu]
    }
}

export def install-with-version [] {
    with-test-env {
        nupm install spam_script -v 0.1.0
        check-file-content 0.1.0
    }
}

export def install-multiple-registries-fail [] {
    with-test-env {
        $env.NUPM_REGISTRIES.test2 = $TEST_REGISTRY_PATH

        let out = try {
            nupm install spam_script
            "wrong value that shouldn't match the assert below"
        } catch {|err|
            $err.msg
        }

        assert ("Multiple registries contain package spam_script" in $out)
    }
}

export def install-package-not-found [] {
    with-test-env {
        let out = try {
            nupm install invalid-package
            "wrong value that shouldn't match the assert below"
        } catch {|err|
            $err.msg
        }

        assert ("Package invalid-package not found in any registry" in $out)
    }
}

export def search-registry [] {
    with-test-env {
        assert ((nupm search spam | length) == 5)
    }
}

export def nupm-status-module [] {
    with-test-env {
        let files = (nupm status tests/packages/spam_module).files
        assert ($files.0 ends-with (
            [tests packages spam_module spam_module mod.nu] | path join))
        assert ($files.1.0 ends-with (
            [tests packages spam_module script.nu] | path join))
    }
}

export def env-vars-are-set [] {
    (hide-env --ignore-errors
        NUPM_HOME
        NUPM_TEMP
        NUPM_CACHE
        NUPM_REGISTRIES)

    use ../nupm

    assert equal $env.NUPM_HOME $dirs.DEFAULT_NUPM_HOME
    assert equal $env.NUPM_TEMP $dirs.DEFAULT_NUPM_TEMP
    assert equal $env.NUPM_CACHE $dirs.DEFAULT_NUPM_CACHE
    (assert equal
        $env.NUPM_REGISTRIES
        ($env.NUPM_REGISTRIES | merge $dirs.DEFAULT_NUPM_REGISTRIES))
}

export def generate-local-registry [] {
    with-test-env {
        mkdir ($env.NUPM_TEMP | path join packages registry)

        let reg_file = $TEST_REGISTRY_PATH
        let tmp_reg_file = [
            $env.NUPM_TEMP packages registry test_registry.nuon
        ]
        | path join

        touch $tmp_reg_file

        [spam_script spam_script_old spam_custom spam_module] | each {|pkg|
            cd ([tests packages $pkg] | path join)
            nupm publish $tmp_reg_file --local --save --path (".." | path join $pkg)
        }

        do {
            let pkg = "spam_git"
            cd ([tests packages $pkg] | path join)
            nupm publish $tmp_reg_file --git --save --info {url: "https://github.com/nushell/nupm.git" revision: "main"} --path $"tests/packages/($pkg)"
        }

        let actual = open $tmp_reg_file | to nuon
        let expected = open $reg_file | to nuon

        assert equal $actual $expected
    }
}

export def registry-list [] {
    with-test-env {
        # Get list of registries
        let registries = nupm registry list

        # Should have test registry from test environment
        assert equal ($registries | length) 1
        assert equal $registries.0.name "test"
        assert equal $registries.0.url $TEST_REGISTRY_PATH
    }
}

export def registry-add [] {
    with-test-env {
        # Add a new registry
        nupm registry add test-registry https://example.com/test.nuon

        # Verify registry was added
        let registries = nupm registry list
        assert equal ($registries | length) 2

        let test_reg = $registries | where name == "test-registry" | first
        assert equal $test_reg.name "test-registry"
        assert equal $test_reg.url "https://example.com/test.nuon"

        # Try to add duplicate registry (should fail)
        let add_result = try {
            nupm registry add test-registry https://duplicate.com/test.nuon
            "should not reach here"
        } catch {|err|
            $err.msg
        }

        assert ("Registry 'test-registry' already exists" in $add_result)

        # Add another registry
        nupm registry add another-registry ./local-registry.nuon

        let registries_final = nupm registry list
        assert equal ($registries_final | length) 3

        let another_reg = $registries_final | where name == "another-registry" | first
        assert equal $another_reg.name "another-registry"
        assert equal $another_reg.url "./local-registry.nuon"
    }
}

export def registry-set-url [] {
    with-test-env {
        # Add a registry first
        nupm registry add test-registry https://example.com/test.nuon

        # Update the registry URL
        nupm registry set-url test-registry https://updated-example.com/registry.nuon

        # Verify URL was updated
        let registries = nupm registry list
        let test_reg = $registries | where name == "test-registry" | first
        assert equal $test_reg.url "https://updated-example.com/registry.nuon"

        # Update again to different URL
        nupm registry set-url test-registry ./local-path.nuon

        let registries_updated = nupm registry list
        let test_reg_updated = $registries_updated | where name == "test-registry" | first
        assert equal $test_reg_updated.url "./local-path.nuon"
    }
}

export def registry-remove [] {
    with-test-env {
        # Add registries first
        nupm registry add test-registry https://example.com/test.nuon
        nupm registry add another-registry https://another.com/registry.nuon

        # Verify both were added
        let registries_before = nupm registry list
        assert equal ($registries_before | length) 3  # 1 default + 2 added

        # Remove one registry
        nupm registry remove test-registry

        # Verify registry was removed
        let registries_after = nupm registry list
        assert equal ($registries_after | length) 2
        assert equal ($registries_after | where name == "test-registry" | length) 0
        assert equal ($registries_after | where name == "another-registry" | length) 1

        # Remove the other registry
        nupm registry remove another-registry

        let registries_final = nupm registry list
        assert equal ($registries_final | length) 1  # Only default registry left
    }
}

export def registry-rename [] {
    with-test-env {
        # Add a registry first
        nupm registry add test-registry https://example.com/test.nuon

        # Rename the registry
        nupm registry rename test-registry renamed-registry

        # Verify registry was renamed
        let registries = nupm registry list
        assert equal ($registries | where name == "test-registry" | length) 0
        assert equal ($registries | where name == "renamed-registry" | length) 1

        let renamed_reg = $registries | where name == "renamed-registry" | first
        assert equal $renamed_reg.url "https://example.com/test.nuon"

        # Rename again
        nupm registry rename renamed-registry final-name

        let registries_final = nupm registry list
        let final_reg = $registries_final | where name == "final-name" | first
        assert equal $final_reg.url "https://example.com/test.nuon"
        assert equal ($registries_final | where name == "renamed-registry" | length) 0
    }
}

export def registry-describe [] {
    with-test-env {
        # Describe the test registry that's already configured
        let description = nupm registry describe test

        # Verify we get package information
        assert (($description | length) > 0)

        # Check for expected packages from the test registry
        let spam_scripts = $description | where name == "spam_script"
        assert (($spam_scripts | length) > 0)

        # Check that we have the latest version
        let spam_script_latest = $spam_scripts | where version == "0.2.0"
        if (($spam_script_latest | length) > 0) {
            let pkg = $spam_script_latest | first
            assert equal $pkg.name "spam_script"
            assert equal $pkg.source "local"
            assert equal $pkg.version "0.2.0"
        }

        # Test error case with non-existent registry
        let describe_result = try {
            nupm registry describe non-existent-registry
            "should not reach here"
        } catch {|err|
            $err.msg
        }

        assert ("Registry 'non-existent-registry' not found" in $describe_result)
    }
}

# Use two local commits so the requested revision differs from the default HEAD.
# No remote repository, global Git configuration, or user shell configuration.
def git-revision-fixture [] {
    let source = $env.NUPM_TEMP | path join source
    mkdir $source
    do {
        cd $source
        git init --initial-branch=main | ignore
        git remote add origin $source
        {name: revision_fixture, type: module, version: "0.0.1", description: "Local test fixture", license: MIT}
        | to nuon | save nupm.nuon
        mkdir revision_fixture
        'export def marker [] { "A" }' | save revision_fixture/mod.nu
        "A" | save revision_fixture/marker.txt
        git add . | ignore
        git -c user.name="Nupm test fixture" -c user.email="fixture@example.invalid" commit -m "Fixture A" | ignore
        let revision = git rev-parse HEAD | str trim
        "B" | save --force revision_fixture/marker.txt
        git add . | ignore
        git -c user.name="Nupm test fixture" -c user.email="fixture@example.invalid" commit -m "Fixture B" | ignore
        let normalized = $source | str replace --all '\' '/'
        let url = "file://" + (if ($normalized | str starts-with '/') { $normalized } else { '/' + $normalized })
        {source: $source, url: $url, revision: $revision, head: (git rev-parse HEAD | str trim)}
    }
}

def publish-revision-fixture [fixture: record, revision: string] {
    let registry = $env.NUPM_TEMP | path join registry.nuon
    touch $registry
    do {
        cd $fixture.source
        nupm publish $registry --git --info {url: $fixture.url, revision: $revision} --path "." --save
    }
    $registry
}

export def install-pinned-git-revision [] {
    with-test-env {
        let fixture = git-revision-fixture
        assert ($fixture.revision != $fixture.head)
        let registry = publish-revision-fixture $fixture $fixture.revision
        nupm install revision_fixture --registry $registry --no-confirm
        let installed = $env.NUPM_HOME | path join modules revision_fixture marker.txt
        assert equal (open --raw $installed) "A"
        let cloned = ls ($env.NUPM_CACHE | path join git) | where type == dir | get name
        assert equal ($cloned | length) 1
        do {
            cd ($cloned | first)
            assert equal (git rev-parse HEAD | str trim) $fixture.revision
        }
    }
}

export def install-invalid-git-revision [] {
    with-test-env {
        let fixture = git-revision-fixture
        let registry = publish-revision-fixture $fixture "missing-test-revision"
        let out = try {
            nupm install revision_fixture --registry $registry --no-confirm
            "should not reach here"
        } catch {|err| $err.msg }
        assert ("Error cloning repository" in $out)
        assert (not ($env.NUPM_HOME | path join modules revision_fixture | path exists))
    }
}

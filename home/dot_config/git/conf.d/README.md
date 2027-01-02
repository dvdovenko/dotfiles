# Local Git identities

`~/.gitconfig` is the same on every machine and includes `default.gitconfig` from this directory.
Only the `.example` file is in the repository: names, emails and keys stay on the machine.

```sh
cd ~/.config/git/conf.d
cp default.gitconfig.example default.gitconfig # Then fill in your values.
```

For another identity, create `<name>.gitconfig` here and add an `[includeIf "gitdir:..."]` block to
`default.gitconfig`, as in the example. Do not edit `~/.gitconfig`: chezmoi overwrites it.

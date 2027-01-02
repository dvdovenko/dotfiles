# Boots the server modules in a VM. The disk layout is the one part it replaces.
{
  pkgs,
  specialArgs,
  modules,
}:

pkgs.testers.runNixOSTest {
  name = "server";
  node = { inherit specialArgs; };
  # The modules set nixpkgs.config themselves, as on a real host.
  node.pkgsReadOnly = false;

  nodes.server = { lib, pkgs, ... }: {
    imports = modules;
    dotfiles.disk = "/dev/vda";
    users.users.admin.openssh.authorizedKeys.keys = [ "ssh-ed25519 test" ];
    environment.systemPackages = [ pkgs.python3 ];
    services.tailscale.enable = true;

    dotfiles.apps = {
      private = {
        command = "${lib.getExe pkgs.python3} -c 'import http.server, os; http.server.test(http.server.SimpleHTTPRequestHandler, port=int(os.environ[\"PORT\"]), bind=os.environ[\"HOST\"])'";
        port = 3000;
      };
      internal = {
        command = "${lib.getExe pkgs.python3} -c 'import http.server, os; http.server.test(http.server.SimpleHTTPRequestHandler, port=int(os.environ[\"PORT\"]), bind=os.environ[\"HOST\"])'";
        port = 3001;
        tailnet = true;
      };
    };
  };
  nodes.client = { };

  testScript = ''
    user = "admin"
    start_all()
    server.wait_for_unit("multi-user.target")
    client.wait_for_unit("multi-user.target")

    with subtest("dotfiles are applied for the user"):
        server.succeed(f"test -f /home/{user}/.zshenv -a -f /home/{user}/.config/tmux/tmux.conf")
        server.succeed(f"test $(stat -c %U /home/{user}/.zshenv) = {user}")
        server.succeed(f"su - {user} -c 'zsh -ic true'")

    with subtest("sudo works without a password, SSH only with a key"):
        server.succeed(f"su - {user} -c 'sudo -n true'")
        sshd = server.succeed("sshd -T").lower()
        assert "passwordauthentication no" in sshd, sshd
        assert "permitrootlogin no" in sshd, sshd

    with subtest("apps run sandboxed"):
        server.wait_for_open_port(3000)
        server.wait_for_open_port(3001)
        server.succeed("curl -fsS http://127.0.0.1:3000/")
        assert "yes" in server.succeed("systemctl show -p DynamicUser app-private")
        assert "AF_NETLINK" in server.succeed("systemctl show -p RestrictAddressFamilies app-private")

    with subtest("only SSH is reachable from the network"):
        client.succeed("timeout 10 bash -c '</dev/tcp/server/22'")
        client.fail("timeout 10 bash -c '</dev/tcp/server/3000'")
        client.fail("timeout 10 bash -c '</dev/tcp/server/3001'")
  '';
}

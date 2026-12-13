{ ... }:
{
  "services/koito" = {
    type = "zfs_fs";
    mountpoint = "/var/lib/private/koito";
    options = {
      mountpoint = "legacy";
      quota = "20G";
      recordsize = "128K";
      "sanoid:autosnap" = "true";
    };
  };
}

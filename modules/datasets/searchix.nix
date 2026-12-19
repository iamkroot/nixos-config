{ ... }:
{
  "services/searchix" = {
    type = "zfs_fs";
    mountpoint = "/var/lib/searchix";
    options = {
      mountpoint = "legacy";
      quota = "10G";
      recordsize = "16K";
      "sanoid:autosnap" = "false";
      "syncoid:sync" = "no";
    };
  };
}

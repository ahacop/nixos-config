# Reading ebooks and PDFs: Foliate and zathura, and epub and PDF files open
# in them.
{
  flake.modules.homeManager.ebook-reading =
    { pkgs, ... }:
    {
      home.packages = [
        pkgs.foliate
        pkgs.zathura
      ];

      xdg.mimeApps.defaultApplications = {
        "application/epub+zip" = [ "com.github.johnfactotum.Foliate.desktop" ];
        "application/pdf" = [ "org.pwmt.zathura.desktop" ];
      };
    };
}

# Maintainer: your name <your@email.com>
pkgname=aniclist-cli-git
pkgver=r1.0
pkgrel=1
pkgdesc="Terminal AniList client — browse, watch and track anime from the CLI or Launcher"
arch=('any')
url="https://github.com/yousirnem/anilist"
license=('MIT')
depends=('bash' 'curl' 'jq' 'mpv' 'ani-cli' 'libnotify')
optdepends=(
    'rofi: graphical picker (alternative to wofi)'
    'wofi: graphical picker (alternative to rofi)'
    'python: Discord Rich Presence support'
)
makedepends=('git')
provides=('aniclist-cli')
conflicts=('aniclist-cli')
source=("$pkgname::git+${url}.git")
sha256sums=('SKIP')

pkgver() {
    cd "$pkgname"
    printf "r%s.%s" "$(git rev-list --count HEAD)" "$(git rev-parse --short HEAD)"
}

package() {
    cd "$pkgname"
    DESTDIR="$pkgdir" PREFIX="/usr" bash install.sh

    # License
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
}

#import <UIKit/UIKit.h>
#include <cstdlib>
#include <string>
#include <vector>
#include <rex/app/title_app.h>
#include <rex/ui/ui_system.h>
#include "game_overlay.h"
#include "game_settings.h"
#include <SDL3/SDL_hints.h>
#include <SDL3/SDL_main.h>

#if defined(CRSS_LINK_TEST)
// Only a link check in CI. This target never produces an IPA.
static const rex::ppc::PPCImage kPPCImageConfig{};
#else
#include "crysis3_init.h"
#endif

extern "C" char* CSChooseDisc(int32_t*);
extern "C" void CSHideGate();

namespace {
using Options = std::vector<std::string>;
class Session final : public rex::app::TitleApp {
 public:
  Session(): TitleApp("crysis3", kPPCImageConfig) {}
};

void mark(NSURL* documents, NSString* state) {
  NSURL* url = [documents URLByAppendingPathComponent:@"last-launch.txt"];
  NSString* entry = [NSString stringWithFormat:@"%@\n%@\n", NSDate.date, state];
  [entry writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

Options configuration(NSURL* documents, const char* disc, bool metal) {
  Options flags;
  flags.emplace_back(std::string("--title.game_root=") + disc);
  flags.emplace_back(std::string("--app.root=") + documents.fileSystemRepresentation);
  flags.emplace_back("--hid.shared_pads=true");
  flags.emplace_back("--apu.driver=remoteio");
  flags.emplace_back("--ui.sdl.high_pixel_density=false");
  flags.emplace_back(metal ? "--gpu.driver=metal" : "--gpu.driver=vulkan");
  if (!metal) {
    // Leave the three experimental readback/resolve optimisations at their defaults.
    flags.emplace_back("--gpu.xenos.allow_invalid_fetch_constants=true");
    flags.emplace_back("--gpu.xenos.readback_resolve=fast");
    flags.emplace_back("--gpu.xenos.gamma_render_target_as_unorm16=false");
    flags.emplace_back("--gpu.anisotropic_override=-1");
  }
  AppendGraphicsPreferences(flags);
  return flags;
}

CrysisGameOverlay* connectInput(Session& session) {
  const auto native = session.GetUI().GetNativeWindow();
  if (!native || native->type != rex::NativeWindow::Type::kUIKit) return nil;
  UIWindow* window = (__bridge UIWindow*)native->window;
  [window makeKeyAndVisible];
  auto* pad = [[CrysisGameOverlay alloc] initWithGraphics:session.GetGraphics()];
  pad.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  pad.frame = window.bounds;
  [window addSubview:pad];
  return pad;
}
}

int main(int, char**) {
  @autoreleasepool {
    NSURL* docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                                     inDomains:NSUserDomainMask].firstObject;
    if (!docs.fileSystemRepresentation) return EXIT_FAILURE;
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");
    int32_t metal = 0;
    char* selected = CSChooseDisc(&metal);
    if (!selected) return EXIT_FAILURE;
    const auto args = configuration(docs, selected, metal != 0);
    std::free(selected);
    mark(docs, metal ? @"Инициализация Metal" : @"Инициализация Vulkan");
    Session session;
    if (!session.Init(rex::CLIArgList::Parse(args))) {
      mark(docs, @"Ошибка инициализации. Проверьте подпись библиотек и доступную память.");
      CSHideGate();
      return session.Shutdown();
    }
    CSHideGate();
    CrysisGameOverlay* pad = connectInput(session);
    mark(docs, @"Подключение диска и запуск");
    if (!session.LaunchTitle()) {
      mark(docs, @"Ошибка запуска. Проверьте локальную доступность выбранного образа.");
    } else {
      mark(docs, @"Запуск принят движком");
      while (session.RunFrame()) {
        @autoreleasepool { [pad refresh]; }
      }
      mark(docs, @"Цикл игры завершён");
    }
    [pad disconnect];
    [pad removeFromSuperview];
    return session.Shutdown();
  }
}

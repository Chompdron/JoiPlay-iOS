// Une JoiPlay con las bibliotecas oficiales de Godot para iOS, que esperan ser la app entera: con su
// propio delegado, una ventana sin escena y los datos en Documentos. Aquí solo se usa lo que hace
// falta para enseñar el juego en una pantalla de JoiPlay.
//
// Se compila una vez por motor, con GODOT_VERSION: 30603, 40401 o 40800. Las clases del motor se
// declaran a mano, solo con lo que se usa, para no necesitar su código fuente.

#import "GodotHost.h"

#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <unistd.h>

#if GODOT_VERSION >= 40500
#define GameView GDTView
#define GameViewController GDTViewController
#define GameRenderer GDTViewRenderer
#define GameOS OS_AppleEmbedded
#define GameDisplay DisplayServerAppleEmbedded
#define engine_main apple_embedded_main
#define engine_finish apple_embedded_finish
#define engine_plugins_initialize godot_apple_embedded_plugins_initialize
#define engine_plugins_deinitialize godot_apple_embedded_plugins_deinitialize
#elif GODOT_VERSION >= 40000
#define GameView GodotView
#define GameViewController ViewController
#define GameRenderer GodotViewRenderer
#define GameOS OS_IOS
#define GameDisplay DisplayServerIOS
#define engine_main ios_main
#define engine_finish ios_finish
#define engine_plugins_initialize godot_ios_plugins_initialize
#define engine_plugins_deinitialize godot_ios_plugins_deinitialize
#else
#define GameView GodotView
#define GameViewController ViewController
#define GameRenderer GodotViewRenderer
#define GameOS OSIPhone
#define engine_main iphone_main
#define engine_finish iphone_finish
#define engine_plugins_initialize godot_ios_plugins_initialize
#define engine_plugins_deinitialize godot_ios_plugins_deinitialize
#endif

// MARK: - Motor

@interface GameView : UIView
- (void)startRendering;
- (void)stopRendering;
#if GODOT_VERSION < 40500
@property(assign, nonatomic) BOOL useCADisplayLink;
@property(assign, nonatomic) NSTimeInterval renderingInterval;
#endif
@end

@interface GameViewController : UIViewController
@property(nonatomic, readonly, strong) GameView *godotView;
@end

@interface GameRenderer : NSObject
- (void)renderOnView:(UIView *)view;
@end

#if GODOT_VERSION >= 40500
@interface GDTAppDelegateService : NSObject
+ (void)setViewController:(GameViewController *)viewController;
@end
#else
@interface AppDelegate : NSObject
@end
#endif

class GameOS {
public:
	static GameOS *get_singleton();
	bool iterate();
	void on_focus_out();
	void on_focus_in();
	void on_enter_background();
	void on_exit_background();
#if GODOT_VERSION >= 40500
	void audio_driver_start();
	void audio_driver_stop();
#elif GODOT_VERSION < 40000
	void key(uint32_t p_key, bool p_pressed);
#endif
};

#if GODOT_VERSION >= 40000
enum class Key : int;
enum class KeyLocation : int;

class GameDisplay {
public:
	static GameDisplay *get_singleton();
	void key(Key p_key, char32_t p_char, Key p_unshifted, Key p_physical, NSInteger p_modifier, bool p_pressed, KeyLocation p_location);
};

extern int engine_main(int argc, char **argv);
#else
// El destructor hace que el compilador pase la clase por referencia, como la de verdad. No libera la
// memoria: solo se crean dos.
class String {
	void *data;

public:
	static String utf8(const char *p_utf8, int p_len = -1);
	~String() {}
};

extern int engine_main(int argc, char **argv, String p_data_dir, String p_cache_dir);
#endif

extern void engine_finish();

// Aquí registra Xcode los complementos de cada juego exportado para iOS.
void engine_plugins_initialize() {}
void engine_plugins_deinitialize() {}

// MARK: - Carpetas

static NSString *user_folder;
static NSString *cache_folder;
static NSString *executable;

/// El motor pregunta aquí dónde está Documentos para usarla como `user://`. Al definir la función
/// dentro del marco, sus llamadas llegan a esta y cada juego tiene su carpeta.
extern "C" NSArray<NSString *> *NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory directory, NSSearchPathDomainMask domains, BOOL expandTilde) {
	if (directory == NSDocumentDirectory && user_folder) {
		return @[ user_folder ];
	}
	if (directory == NSCachesDirectory && cache_folder) {
		return @[ cache_folder ];
	}
	NSMutableArray<NSString *> *paths = [NSMutableArray array];
	for (NSURL *url in [NSFileManager.defaultManager URLsForDirectory:directory inDomains:domains]) {
		[paths addObject:url.path];
	}
	return paths;
}

/// Lo mismo con su ejecutable, que es la única forma de abrir un paquete: desde la 4.6, las bibliotecas
/// oficiales no admiten `--main-pack` ni `--path`.
extern "C" int _NSGetExecutablePath(char *buffer, uint32_t *size) {
	const char *path = (executable ?: NSBundle.mainBundle.executablePath).fileSystemRepresentation;
	uint32_t needed = (uint32_t)strlen(path) + 1;
	if (*size < needed) {
		*size = needed;
		return -1;
	}
	memcpy(buffer, path, needed);
	return 0;
}

// MARK: - Cambios en el motor

static GameViewController *game;
static void (*on_quit)(void);
static bool finished = false;

/// El motor dibuja aquí cada fotograma e ignora que el juego haya pedido cerrarse.
static void render_frame(id self, SEL _cmd, UIView *view) {
	GameOS *os = GameOS::get_singleton();
	if (finished || !os || !os->iterate()) {
		return;
	}
	finished = true;
	[game.godotView stopRendering];
	if (on_quit) {
		on_quit();
	}
}

#if GODOT_VERSION < 40500
static id current_view_controller(id self, SEL _cmd) {
	return game;
}
#else
static void do_nothing(id self, SEL _cmd) {}
#endif

static void patch_engine() {
	class_replaceMethod([GameRenderer class], @selector(renderOnView:), (IMP)render_frame, "v@:@");
#if GODOT_VERSION < 40500
	// La original solo devuelve la pantalla que crea el delegado de Godot.
	class_replaceMethod(object_getClass([AppDelegate class]), NSSelectorFromString(@"viewController"), (IMP)current_view_controller, "@@:");
#else
	// Cambia los métodos de la pantalla principal de la app, que aquí es la de JoiPlay.
	class_replaceMethod([GameViewController class], NSSelectorFromString(@"propagateUIPreferencesToRootViewController"), (IMP)do_nothing, "v@:");
#endif
}

/// Una llamada o una alarma paran el sonido; al terminar hay que volver a ponerlo.
static void observe_audio_interruptions() {
	[NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionInterruptionNotification
													object:AVAudioSession.sharedInstance
													 queue:NSOperationQueue.mainQueue
												usingBlock:^(NSNotification *notification) {
													GameOS *os = GameOS::get_singleton();
													if (finished || !os) {
														return;
													}
													NSNumber *type = notification.userInfo[AVAudioSessionInterruptionTypeKey];
													bool began = type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan;
#if GODOT_VERSION >= 40500
													if (began) {
														os->audio_driver_stop();
													} else {
														os->audio_driver_start();
													}
#else
													if (began) {
														os->on_focus_out();
													} else {
														os->on_focus_in();
													}
#endif
												}];
}

// MARK: - Funciones para JoiPlay

int joi_godot_setup(const char *executablePath, const char *gameDir, const char *userDir, const char *cacheDir, void (*quit)(void)) {
	executable = @(executablePath);
	user_folder = @(userDir);
	cache_folder = @(cacheDir);
	on_quit = quit;
	patch_engine();

	// El motor guarda los punteros: no se liberan.
	static char *argv[] = { strdup(executablePath), nullptr };
#if GODOT_VERSION >= 40000
	int code = engine_main(1, argv);
#else
	int code = engine_main(1, argv, String::utf8(userDir), String::utf8(cacheDir));
#endif
	if (code != 0) {
		return code;
	}

	// El paquete ya está abierto. El juego busca sus archivos sueltos al lado del ejecutable o en la
	// carpeta de trabajo, que en el ordenador son la suya.
	chdir(gameDir);
	executable = [@(gameDir) stringByAppendingPathComponent:@"juego"];

	game = [[GameViewController alloc] init];
#if GODOT_VERSION >= 40500
	[GDTAppDelegateService setViewController:game];
#else
	game.godotView.useCADisplayLink = YES;
	game.godotView.renderingInterval = 1.0 / 60;
#endif

	// La categoría que usan los juegos de Godot en iOS si no piden otra.
	[AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryAmbient error:nil];
	observe_audio_interruptions();
	return 0;
}

void *joi_godot_view_controller(void) {
	return (__bridge void *)game;
}

void joi_godot_set_active(bool active) {
	GameOS *os = GameOS::get_singleton();
	if (finished || !os) {
		return;
	}
	if (active) {
		os->on_focus_in();
	} else {
		os->on_focus_out();
	}
}

void joi_godot_set_background(bool background) {
	GameOS *os = GameOS::get_singleton();
	if (finished || !os) {
		return;
	}
	if (background) {
		os->on_enter_background();
	} else {
		os->on_exit_background();
	}
}

void joi_godot_key(int code, bool special, bool pressed) {
	if (finished) {
		return;
	}
#if GODOT_VERSION >= 40000
	GameDisplay *display = GameDisplay::get_singleton();
	if (!display) {
		return;
	}
	Key key = (Key)(special ? (1 << 22) | code : code);
	char32_t character = special ? 0 : (code >= 'A' && code <= 'Z' ? code + 32 : code);
	display->key(key, character, key, key, 0, pressed, (KeyLocation)0);
#else
	GameOS *os = GameOS::get_singleton();
	if (os) {
		os->key(special ? (1 << 24) | code : code, pressed);
	}
#endif
}

void joi_godot_finish(void) {
	finished = true;
	[game.godotView stopRendering];
	engine_finish();
}

#include <SDL3/SDL.h>
/* SDL_RunApp (tvOS: UIKit's launch runs the app's main); never SDL's own main. */
#define SDL_MAIN_HANDLED 1
#include <SDL3/SDL_main.h>

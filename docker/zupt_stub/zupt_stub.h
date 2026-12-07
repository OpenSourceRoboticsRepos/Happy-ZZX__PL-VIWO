// Force-included (-include) into every viw translation unit: complete types for the unreleased ZUPT code.
#ifndef VIW_ZUPT_STUB_FORCE_H
#define VIW_ZUPT_STUB_FORCE_H
#ifdef __cplusplus
#include <memory>
#include <stdexcept>
#include "OptionsZupt.h"
namespace viw {
class State; class Propagator; class UpdaterWheel; class UpdaterCamera;
class ZuptUpdater {
public:
  ZuptUpdater(std::shared_ptr<State>, std::shared_ptr<Propagator>, std::shared_ptr<UpdaterWheel>, std::shared_ptr<UpdaterCamera>) {
    throw std::runtime_error("ZUPT is not available (code not released upstream)");
  }
};
} // namespace viw
#endif
#endif

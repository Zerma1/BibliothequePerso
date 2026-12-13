#include "etat_reseau.h"

#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Networking.Connectivity.h>

#include <string>

namespace {

constexpr char kNomCanalReseau[] = "bibliotheque_perso/reseau";
constexpr char kMethodeLireTypeReseau[] = "lireTypeReseau";

constexpr char kAucun[] = "aucun";
constexpr char kNonFacture[] = "non_facture";
constexpr char kFacture[] = "facture";

// Type du reseau utilise pour Internet (voir etat_reseau.h). Peut lever
// winrt::hresult_error. Appele sur le fil de la fenetre (COM deja initialise
// en STA par main.cpp) ; l'appel est synchrone et rapide (lecture de l'etat
// tenu par le service de connectivite de Windows).
std::string LireTypeReseau() {
  using namespace winrt::Windows::Networking::Connectivity;
  const ConnectionProfile profil =
      NetworkInformation::GetInternetConnectionProfile();
  if (!profil) {
    return kAucun;
  }
  if (profil.GetNetworkConnectivityLevel() !=
      NetworkConnectivityLevel::InternetAccess) {
    return kAucun;
  }
  const ConnectionCost cout_connexion = profil.GetConnectionCost();
  if (!cout_connexion) {
    return kNonFacture;
  }
  if (cout_connexion.Roaming() || cout_connexion.OverDataLimit()) {
    return kFacture;
  }
  const NetworkCostType type = cout_connexion.NetworkCostType();
  if (type == NetworkCostType::Fixed || type == NetworkCostType::Variable) {
    return kFacture;
  }
  // Unrestricted ou Unknown.
  return kNonFacture;
}

}  // namespace

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
EnregistrerCanalReseau(flutter::BinaryMessenger* messager) {
  auto canal = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messager, kNomCanalReseau, &flutter::StandardMethodCodec::GetInstance());
  canal->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& appel,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             resultat) {
        if (appel.method_name() != kMethodeLireTypeReseau) {
          resultat->NotImplemented();
          return;
        }
        try {
          resultat->Success(flutter::EncodableValue(LireTypeReseau()));
        } catch (const winrt::hresult_error& erreur) {
          // Le cote Dart traite l'erreur comme un type de reseau inconnu.
          resultat->Error("lecture_impossible",
                          winrt::to_string(erreur.message()));
        } catch (...) {
          resultat->Error("lecture_impossible",
                          "Erreur inconnue de l'API de connectivite");
        }
      });
  return canal;
}

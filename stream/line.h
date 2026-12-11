// A connection to who broadcasts.

#pragma once

#include <curl/curl.h>
#include <openssl/evp.h>
#include <strings.h>

#include <atomic>
#include <mutex>
#include <string>

#include "feed.h"

class Line {
 public:
  Line(const std::string& agent, const std::string& referrer) {
    static std::once_flag initialized;
    std::call_once(initialized, [] { curl_global_init(CURL_GLOBAL_DEFAULT); });
    curl_ = curl_easy_init();
    curl_easy_setopt(curl_, CURLOPT_PROTOCOLS_STR, "http,https");
    curl_easy_setopt(curl_, CURLOPT_REDIR_PROTOCOLS_STR, "http,https");
    curl_easy_setopt(curl_, CURLOPT_FOLLOWLOCATION, 1L);
    curl_easy_setopt(curl_, CURLOPT_MAXREDIRS, 10L);
    curl_easy_setopt(curl_, CURLOPT_FAILONERROR, 1L);
    curl_easy_setopt(curl_, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl_, CURLOPT_COOKIEFILE, "");
    curl_easy_setopt(curl_, CURLOPT_USERAGENT, agent.c_str());
    if (!referrer.empty()) curl_easy_setopt(curl_, CURLOPT_REFERER, referrer.c_str());
    curl_easy_setopt(curl_, CURLOPT_CONNECTTIMEOUT, 12L);
    curl_easy_setopt(curl_, CURLOPT_LOW_SPEED_LIMIT, 1L);
    curl_easy_setopt(curl_, CURLOPT_LOW_SPEED_TIME, 15L);
    curl_easy_setopt(curl_, CURLOPT_WRITEFUNCTION, &Line::Came);
    curl_easy_setopt(curl_, CURLOPT_WRITEDATA, this);
    curl_easy_setopt(curl_, CURLOPT_NOPROGRESS, 0L);
    curl_easy_setopt(curl_, CURLOPT_XFERINFOFUNCTION, &Line::Going);
    curl_easy_setopt(curl_, CURLOPT_XFERINFODATA, this);
  }

  ~Line() {
    if (cipher_ != nullptr) EVP_CIPHER_CTX_free(cipher_);
    curl_easy_cleanup(curl_);
  }

  // Before anything is asked, and what is asked then left, from any thread.
  void Begin() { stopped_ = false; }
  void Stop() { stopped_ = true; }

  // A document, whole, into [body]. One wanted as a playlist that is
  // something else is left at its start, as it may have no end: [endless].
  std::string Get(const std::string& url, bool playlist, std::string* body, std::string* at,
                  bool* endless) {
    body_ = body;
    feed_ = nullptr;
    playlist_ = playlist;
    endless_ = false;
    curl_easy_setopt(curl_, CURLOPT_ACCEPT_ENCODING, "");
    std::string why = Perform(url, "");
    char* effective = nullptr;
    curl_easy_getinfo(curl_, CURLINFO_EFFECTIVE_URL, &effective);
    *at = effective != nullptr ? effective : url;
    *endless = endless_;
    return endless_ ? "" : why;
  }

  // Into [feed], deciphered when there is a key.
  std::string Fetch(Feed* feed, const std::string& url, const std::string& range,
                    const std::string& key, const std::string& vector) {
    body_ = nullptr;
    feed_ = feed;
    playlist_ = false;
    ciphered_ = !key.empty();
    if (ciphered_) {
      if (key.size() != 16 || vector.size() != 16) return "Its key is not one.";
      if (cipher_ == nullptr) cipher_ = EVP_CIPHER_CTX_new();
      EVP_DecryptInit_ex(cipher_, EVP_aes_128_cbc(), nullptr,
                         reinterpret_cast<const unsigned char*>(key.data()),
                         reinterpret_cast<const unsigned char*>(vector.data()));
    }
    curl_easy_setopt(curl_, CURLOPT_ACCEPT_ENCODING, nullptr);
    std::string why = Perform(url, range);
    if (ciphered_ && why.empty()) {
      unsigned char last[EVP_MAX_BLOCK_LENGTH];
      int size = 0;
      // Padded wrongly, all before it is whole.
      if (EVP_DecryptFinal_ex(cipher_, last, &size) == 1 && size > 0)
        feed_->Append(reinterpret_cast<char*>(last), size);
    }
    return why;
  }

 private:
  static constexpr size_t kMost = 32 * 1024 * 1024;
  // A lookup fails often in a VM.
  static constexpr int kTries = 3;

  std::string Perform(const std::string& url, const std::string& range) {
    curl_easy_setopt(curl_, CURLOPT_URL, url.c_str());
    curl_easy_setopt(curl_, CURLOPT_RANGE, range.empty() ? nullptr : range.c_str());
    char error[CURL_ERROR_SIZE];
    curl_easy_setopt(curl_, CURLOPT_ERRORBUFFER, error);
    CURLcode result = CURLE_OK;
    for (int tries = 0; tries < kTries && !stopped_; tries++) {
      error[0] = 0;
      came_ = 0;
      if (body_ != nullptr) body_->clear();
      result = curl_easy_perform(curl_);
      if (result != CURLE_COULDNT_RESOLVE_HOST && result != CURLE_COULDNT_CONNECT) break;
      curl_easy_setopt(curl_, CURLOPT_DNS_CACHE_TIMEOUT, 0L);
    }
    curl_easy_setopt(curl_, CURLOPT_DNS_CACHE_TIMEOUT, 60L);
    curl_easy_setopt(curl_, CURLOPT_ERRORBUFFER, nullptr);
    if (stopped_) return "It was stopped.";
    if (result == CURLE_OK) return {};
    long status = 0;
    curl_easy_getinfo(curl_, CURLINFO_RESPONSE_CODE, &status);
    if (status == 401 || status == 403 || status == 451)
      return "Its server does not show it to you, perhaps for the country you are in.";
    if (status == 404 || status == 410) return "It is no longer where the list says.";
    if (status >= 400) return "Its server answered with an error, " + std::to_string(status) + ".";
    switch (result) {
      case CURLE_COULDNT_RESOLVE_HOST:
        return "Its server could not be found.";
      case CURLE_COULDNT_CONNECT:
      case CURLE_OPERATION_TIMEDOUT:
        return "Its server does not answer.";
      case CURLE_PEER_FAILED_VERIFICATION:
        return "Its server's certificate is not valid.";
      default:
        return error[0] != 0 ? std::string(error) + "."
                             : std::string(curl_easy_strerror(result)) + ".";
    }
  }

  static int Going(void* line, curl_off_t, curl_off_t, curl_off_t, curl_off_t) {
    return static_cast<Line*>(line)->stopped_;
  }

  static size_t Came(char* data, size_t size, size_t count, void* line) {
    size *= count;
    return static_cast<Line*>(line)->Take(data, size) ? size : 0;
  }

  bool Take(const char* data, size_t size) {
    if (stopped_) return false;
    came_ += size;
    if (feed_ != nullptr) return Pass(data, size);
    body_->append(data, size);
    if (playlist_ && body_->size() >= 16 && body_->find("#EXTM3U") > 8) {
      endless_ = true;
      return false;
    }
    return body_->size() <= kMost;
  }

  bool Pass(const char* data, size_t size) {
    if (!ciphered_) return feed_->Append(data, size);
    plain_.resize(size + EVP_MAX_BLOCK_LENGTH);
    int plain = 0;
    if (EVP_DecryptUpdate(cipher_, reinterpret_cast<unsigned char*>(&plain_[0]), &plain,
                          reinterpret_cast<const unsigned char*>(data), size) != 1)
      return false;
    return plain == 0 || feed_->Append(plain_.data(), plain);
  }

  CURL* curl_;
  std::atomic<bool> stopped_{false};
  std::string* body_ = nullptr;
  Feed* feed_ = nullptr;
  bool playlist_ = false, endless_ = false, ciphered_ = false;
  size_t came_ = 0;
  EVP_CIPHER_CTX* cipher_ = nullptr;
  std::string plain_;
};

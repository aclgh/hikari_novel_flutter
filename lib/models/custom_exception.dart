import 'package:dio/dio.dart';

const cloudflareChallengeExceptionMessage = "Cloudflare Challenge Detected";
const cloudflare403ExceptionMessage = "You have been blocked by Cloudflare";
const rateLimitExceptionMessage = "Too Many Requests (HTTP 429)";
const serviceUnavailableExceptionMessage = "Service Temporarily Unavailable";
const loginRequiredExceptionMessage = "Login Required";

class CloudflareChallengeException extends DioException {
  CloudflareChallengeException({required super.requestOptions, super.response, super.message = cloudflareChallengeExceptionMessage});
}

class Cloudflare403Exception extends DioException {
  Cloudflare403Exception({required super.requestOptions, super.response, super.message = cloudflare403ExceptionMessage});
}

class RateLimitException extends DioException {
  final Duration? retryAfter;

  RateLimitException({required super.requestOptions, super.response, this.retryAfter, super.message = rateLimitExceptionMessage});
}

class ServiceUnavailableException extends DioException {
  ServiceUnavailableException({required super.requestOptions, super.response, super.message = serviceUnavailableExceptionMessage});
}

class LoginRequiredException extends DioException {
  LoginRequiredException({required super.requestOptions, super.response, super.message = loginRequiredExceptionMessage});
}

class HttpStatusException extends DioException {
  final int statusCode;

  HttpStatusException({required super.requestOptions, required this.statusCode, super.response, String? message})
    : super(message: message ?? "HTTP Error $statusCode");
}

bool isCloudflareChallengeMessage(String msg) => msg.contains(cloudflareChallengeExceptionMessage);

bool isCloudflare403Message(String msg) => msg.contains(cloudflare403ExceptionMessage);

bool isRateLimitMessage(String msg) => msg.contains(rateLimitExceptionMessage);

bool isServiceUnavailableMessage(String msg) => msg.contains(serviceUnavailableExceptionMessage);

bool isLoginRequiredMessage(String msg) => msg.contains(loginRequiredExceptionMessage);

bool isCloudflareError(Object error) {
  if (error is CloudflareChallengeException || error is Cloudflare403Exception) {
    return true;
  }
  final msg = error.toString();
  return isCloudflareChallengeMessage(msg) || isCloudflare403Message(msg);
}

bool isRateLimitOrBlockError(Object error) {
  if (error is CloudflareChallengeException || error is Cloudflare403Exception || error is RateLimitException || error is ServiceUnavailableException) {
    return true;
  }
  final msg = error.toString();
  return isCloudflareChallengeMessage(msg) || isCloudflare403Message(msg) || isRateLimitMessage(msg) || isServiceUnavailableMessage(msg);
}

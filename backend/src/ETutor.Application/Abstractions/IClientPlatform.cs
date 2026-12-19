namespace ETutor.Application.Abstractions;

/// <summary>What kind of app made the request. Only used to shorten browser sessions (D43), never to grant access.</summary>
public interface IClientPlatform
{
    bool IsBrowser { get; }
}

use std::pin::Pin;
use std::task::{Context, Poll};

use futures::Stream;
use rig_core::http_client::{
    BoxedStream as OldBoxedStream, Error as OldError, HttpClientExt as OldHttpClientExt,
    LazyBody as OldLazyBody, MultipartForm as OldMultipartForm, Request as OldRequest,
    Response as OldResponse, Result as OldResult, StreamingResponse as OldStreamingResponse,
    multipart::PartContent as OldPartContent,
};
use rig_http::http_client::{
    BoxedStream as NewBoxedStream, Error as NewError, HttpClientExt as NewHttpClientExt,
    MultipartForm as NewMultipartForm, multipart::Part as NewPart,
};
use rig_reqwest::ReqwestClient;

#[derive(Clone, Debug)]
pub(crate) struct CompatReqwestClient(ReqwestClient);

impl From<reqwest::Client> for CompatReqwestClient {
    fn from(client: reqwest::Client) -> Self {
        Self(ReqwestClient::from(client))
    }
}

impl OldHttpClientExt for CompatReqwestClient {
    fn send<T, U>(
        &self,
        req: OldRequest<T>,
    ) -> impl Future<Output = OldResult<OldResponse<OldLazyBody<U>>>>
    + rig_core::wasm_compat::WasmCompatSend
    + 'static
    where
        T: Into<rig_core::http_client::Bytes>,
        T: rig_core::wasm_compat::WasmCompatSend,
        U: From<rig_core::http_client::Bytes>,
        U: rig_core::wasm_compat::WasmCompatSend + 'static,
    {
        let client = self.0.clone();
        let req = req.map(Into::into);
        async move {
            let response = client.send(req).await.map_err(new_to_old_error)?;
            Ok(response.map(|body| lazy_body::<U>(body)))
        }
    }

    fn send_multipart<U>(
        &self,
        req: OldRequest<OldMultipartForm>,
    ) -> impl Future<Output = OldResult<OldResponse<OldLazyBody<U>>>>
    + rig_core::wasm_compat::WasmCompatSend
    + 'static
    where
        U: From<rig_core::http_client::Bytes>,
        U: rig_core::wasm_compat::WasmCompatSend + 'static,
    {
        let client = self.0.clone();
        let (parts, form) = req.into_parts();
        let req = OldRequest::from_parts(parts, multipart_form(form));
        async move {
            let response = client.send_multipart(req).await.map_err(new_to_old_error)?;
            Ok(response.map(|body| lazy_body::<U>(body)))
        }
    }

    fn send_streaming<T>(
        &self,
        req: OldRequest<T>,
    ) -> impl Future<Output = OldResult<OldStreamingResponse>> + rig_core::wasm_compat::WasmCompatSend
    where
        T: Into<rig_core::http_client::Bytes> + rig_core::wasm_compat::WasmCompatSend,
    {
        let client = self.0.clone();
        let req = req.map(Into::into);
        async move {
            let response = client.send_streaming(req).await.map_err(new_to_old_error)?;
            Ok(response.map(|stream| Box::pin(OldErrorStream(stream)) as OldBoxedStream))
        }
    }
}

fn lazy_body<U>(body: rig_http::http_client::LazyBody) -> OldLazyBody<U>
where
    U: From<rig_core::http_client::Bytes>,
    U: rig_core::wasm_compat::WasmCompatSend + 'static,
{
    Box::pin(async move { body.await.map(U::from).map_err(new_to_old_error) })
}

fn multipart_form(value: OldMultipartForm) -> NewMultipartForm {
    value
        .into_parts()
        .into_iter()
        .fold(NewMultipartForm::new(), |form, part| {
            let (name, content, filename, content_type) = part.into_pieces();
            let mut part = match content {
                OldPartContent::Text(text) => NewPart::text(name, text),
                OldPartContent::Binary(bytes) => NewPart::bytes(name, bytes),
            };
            if let Some(filename) = filename {
                part = part.filename(filename);
            }
            if let Some(content_type) = content_type {
                part = part.content_type(content_type);
            }
            form.part(part)
        })
}

fn new_to_old_error(error: NewError) -> OldError {
    match error {
        NewError::Protocol(error) => OldError::Protocol(error),
        NewError::InvalidStatusCodeWithDetails {
            status,
            body,
            headers,
        } => OldError::InvalidStatusCodeWithDetails {
            status,
            body,
            headers,
        },
        NewError::StreamEnded => OldError::StreamEnded,
        NewError::InvalidContentType(value) => OldError::InvalidContentType(value),
        NewError::Transient(error) | NewError::Permanent(error) => OldError::Instance(error),
        error => OldError::instance(UnknownTransportError(error)),
    }
}

#[derive(Debug)]
struct UnknownTransportError(NewError);

impl std::fmt::Display for UnknownTransportError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "unclassified rig-http transport error: {}", self.0)
    }
}

impl std::error::Error for UnknownTransportError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.0)
    }
}

struct OldErrorStream(NewBoxedStream);

impl Stream for OldErrorStream {
    type Item = Result<rig_core::http_client::Bytes, OldError>;

    fn poll_next(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        match self.0.as_mut().poll_next(cx) {
            Poll::Ready(Some(Ok(bytes))) => Poll::Ready(Some(Ok(bytes))),
            Poll::Ready(Some(Err(error))) => Poll::Ready(Some(Err(new_to_old_error(error)))),
            Poll::Ready(None) => Poll::Ready(None),
            Poll::Pending => Poll::Pending,
        }
    }
}

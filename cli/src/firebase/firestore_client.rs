use super::firestore::{FirestoreDocument, FirestoreFields, FirestoreModel, ListDocumentsResponse};
use super::{FirebaseClient, parse_firebase_response};
use crate::errors::{AppError, Result};
use crate::firebase::firestore::{FirestoreArrayValue, FirestoreValue};
use crate::firebase::firestore_transforms::{
    CommitRequest, CommitResponse, DocumentTransform, FieldTransform, FieldTransformOp,
    FirestoreWrite,
};
use reqwest::StatusCode;
impl FirebaseClient {
    fn firestore_url(&self, path: &str) -> String {
        let route = path.trim_start_matches('/');
        format!(
            "{}/v1/projects/{}/databases/(default)/documents/{}",
            self.firestore_base_url, self.project_id, route
        )
    }
    pub async fn list_documents<T: FirestoreModel>(
        &mut self,
        collection_path: &str,
    ) -> Result<Vec<T>> {
        let url = self.firestore_url(collection_path);
        let mut items = Vec::new();
        let mut page_token: Option<String> = None;

        loop {
            let token = self.valid_id_token().await?.to_owned();
            let mut query: Vec<(&str, &str)> = vec![("pageSize", "300")];
            if let Some(pt) = page_token.as_deref() {
                query.push(("pageToken", pt));
            }
            let resp = self
                .http
                .get(&url)
                .bearer_auth(token)
                .query(&query)
                .send()
                .await?;
            let data =
                parse_firebase_response::<ListDocumentsResponse>(resp, AppError::Firestore).await?;
            for doc in &data.documents {
                items.push(T::from_document(doc)?);
            }
            match data.next_page_token {
                Some(next) if !next.is_empty() => page_token = Some(next),
                _ => break,
            }
        }

        Ok(items)
    }
    #[cfg_attr(
        not(test),
        expect(
            dead_code,
            reason = "API CRUD Firestore conservée pour lectures unitaires futures"
        )
    )]
    pub async fn get_document<T: FirestoreModel>(&mut self, doc_path: &str) -> Result<Option<T>> {
        let token = self.valid_id_token().await?.to_owned();
        let resp = self
            .http
            .get(self.firestore_url(doc_path))
            .bearer_auth(token)
            .send()
            .await?;
        if resp.status() == StatusCode::NOT_FOUND {
            Ok(None)
        } else {
            let data =
                parse_firebase_response::<FirestoreDocument>(resp, AppError::Firestore).await?;
            Ok(Some(T::from_document(&data)?))
        }
    }
    pub async fn create_or_update_document<T: FirestoreModel>(
        &mut self,
        collection_path: &str,
        doc_id: Option<&str>,
        model: &T,
    ) -> Result<T> {
        let token = self.valid_id_token().await?.to_owned();
        let body = FirestoreDocument {
            name: None,
            fields: model.to_fields(),
        };
        let res = match doc_id {
            Some(id) => {
                let doc_path = format!("{}/{}", collection_path.trim_end_matches('/'), id);
                self.http
                    .patch(self.firestore_url(&doc_path))
                    .bearer_auth(&token)
                    .json(&body)
                    .send()
                    .await?
            }
            None => {
                self.http
                    .post(self.firestore_url(collection_path))
                    .bearer_auth(&token)
                    .json(&body)
                    .send()
                    .await?
            }
        };
        let doc = parse_firebase_response::<FirestoreDocument>(res, AppError::Firestore).await?;
        T::from_document(&doc)
    }
    pub async fn patch_fields(
        &mut self,
        doc_path: &str,
        fields: FirestoreFields,
    ) -> Result<FirestoreDocument> {
        let token = self.valid_id_token().await?.to_owned();
        let body = FirestoreDocument { name: None, fields };
        let mask: Vec<(&str, &str)> = body
            .fields
            .keys()
            .map(|k| ("updateMask.fieldPaths", k.as_str()))
            .collect();
        let res = self
            .http
            .patch(self.firestore_url(doc_path))
            .bearer_auth(&token)
            .query(&mask)
            .json(&body)
            .send()
            .await?;
        parse_firebase_response::<FirestoreDocument>(res, AppError::Firestore).await
    }
    fn firestore_commit_url(&self) -> String {
        format!(
            "{}/v1/projects/{}/databases/(default)/documents:commit",
            self.firestore_base_url, self.project_id
        )
    }
    fn firestore_document_name(&self, doc_path: &str) -> String {
        format!(
            "projects/{}/databases/(default)/documents/{}",
            self.project_id,
            doc_path.trim_start_matches('/')
        )
    }
    async fn commit_field_transforms(
        &mut self,
        doc_path: &str,
        field_transforms: Vec<FieldTransform>,
    ) -> Result<()> {
        if field_transforms.is_empty() {
            return Ok(());
        }
        let token = self.valid_id_token().await?.to_owned();
        let cli = CommitRequest {
            writes: vec![FirestoreWrite {
                transform: DocumentTransform {
                    document: self.firestore_document_name(doc_path),
                    field_transforms,
                },
            }],
        };
        let resp = self
            .http
            .post(self.firestore_commit_url())
            .bearer_auth(&token)
            .json(&cli)
            .send()
            .await?;
        parse_firebase_response::<CommitResponse>(resp, AppError::Firestore).await?;
        Ok(())
    }
    pub async fn array_union(
        &mut self,
        doc_path: &str,
        field: &str,
        values: &[&str],
    ) -> Result<()> {
        if values.is_empty() {
            return Ok(());
        }
        let array = FirestoreArrayValue {
            values: values.iter().map(|&v| FirestoreValue::string(v)).collect(),
        };
        let op = FieldTransformOp::AppendMissingElements(array);
        let transform = FieldTransform {
            field_path: field.to_owned(),
            op,
        };
        self.commit_field_transforms(doc_path, vec![transform])
            .await
    }
    pub async fn array_remove(
        &mut self,
        doc_path: &str,
        field: &str,
        values: &[&str],
    ) -> Result<()> {
        if values.is_empty() {
            return Ok(());
        }
        let array = FirestoreArrayValue {
            values: values.iter().map(|&v| FirestoreValue::string(v)).collect(),
        };
        let op = FieldTransformOp::RemoveAllFromArray(array);
        let transform = FieldTransform {
            field_path: field.to_owned(),
            op,
        };
        self.commit_field_transforms(doc_path, vec![transform])
            .await
    }
    pub async fn delete_document(&mut self, doc_path: &str) -> Result<()> {
        let token = self.valid_id_token().await?.to_owned();
        let resp = self
            .http
            .delete(self.firestore_url(doc_path))
            .bearer_auth(token)
            .send()
            .await?;
        parse_firebase_response::<serde_json::Value>(resp, AppError::Firestore).await?;
        Ok(())
    }
}

#[cfg(test)]
#[path = "../tests/firestore_client.rs"]
mod tests;
